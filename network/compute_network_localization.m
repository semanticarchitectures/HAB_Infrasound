function network_result = compute_network_localization(detections, network_config, atm_profile)
% COMPUTE_NETWORK_LOCALIZATION Top-level dispatcher for network source localization
%
% Performs TDOA and bearing-based source localization using a configured
% network topology. Supports hub-and-spoke, uniform mesh, and swarm topologies
% with platform count 2-20 and positions in geographic coordinates.
%
% Localization strategy by number of detecting platforms:
%   >= 3: TDOA multilateration with error ellipse; falls back to bearing if fails
%   == 2: Bearing intersection (if crossing angle >= 15 degrees)
%   == 1: Bearing-only reporting
%
% Input:
%   detections      - struct array (one per platform) with fields:
%     .time_of_arrival - scalar seconds (absolute detection time)
%     .bearing         - scalar degrees (0-360, measured from true north)
%     .snr_dB          - scalar dB (signal-to-noise ratio at detection)
%     .position        - [x, y] km
%     .platform_id     - string or char
%   network_config  - struct:
%     .topology       - 'hub_spoke'|'mesh'|'swarm'
%     .platforms      - struct array with .position, .type, .sensor_config
%     .max_error_km   - scalar (localization failure threshold)
%     .sound_speed_uncertainty_km_s - scalar
%   atm_profile     - struct (Atmospheric_Profile)
%
% Output:
%   network_result (struct):
%     .source_estimate      - [x, y] km
%     .error_ellipse        - struct: .semi_major_km, .semi_minor_km, .orientation_deg
%     .tdoa_matrix          - [P x P] double, seconds
%     .bearings             - [P x 1] double, degrees
%     .localization_success - logical
%     .method_used          - 'tdoa_multilateration'|'bearing_intersection'|'bearing_only'
%
% Requirements: 5.4, 10.2, 10.3, 10.7

    %% Input validation
    if nargin < 3
        error('compute_network_localization:invalidInput', ...
            'detections, network_config, and atm_profile are required.');
    end

    if isempty(detections)
        error('compute_network_localization:invalidInput', ...
            'detections array must be non-empty.');
    end

    % Validate detections struct fields
    required_det_fields = {'time_of_arrival', 'bearing', 'snr_dB', 'position', 'platform_id'};
    for f = 1:length(required_det_fields)
        if ~isfield(detections, required_det_fields{f})
            error('compute_network_localization:invalidInput', ...
                'detections must have field: %s', required_det_fields{f});
        end
    end

    % Validate network_config
    if ~isfield(network_config, 'topology')
        error('compute_network_localization:invalidInput', ...
            'network_config must have field: topology');
    end
    if ~isfield(network_config, 'platforms')
        error('compute_network_localization:invalidInput', ...
            'network_config must have field: platforms');
    end
    if ~isfield(network_config, 'max_error_km')
        error('compute_network_localization:invalidInput', ...
            'network_config must have field: max_error_km');
    end
    if ~isfield(network_config, 'sound_speed_uncertainty_km_s')
        error('compute_network_localization:invalidInput', ...
            'network_config must have field: sound_speed_uncertainty_km_s');
    end

    %% Validate topology
    valid_topologies = {'hub_spoke', 'mesh', 'swarm'};
    if ~ismember(network_config.topology, valid_topologies)
        error('compute_network_localization:invalidTopology', ...
            'topology must be one of: hub_spoke, mesh, swarm. Got: %s', ...
            network_config.topology);
    end

    %% Validate platform count (2-20)
    num_platforms = length(network_config.platforms);
    if num_platforms < 2 || num_platforms > 20
        error('compute_network_localization:invalidPlatformCount', ...
            'Platform count must be between 2 and 20. Got: %d', num_platforms);
    end

    %% Validate platform positions are in geographic coordinates
    for i = 1:num_platforms
        if ~isfield(network_config.platforms(i), 'position')
            error('compute_network_localization:invalidPosition', ...
                'Each platform must have a .position field. Platform %d is missing it.', i);
        end
        pos = network_config.platforms(i).position;
        if isempty(pos) || ~isnumeric(pos) || length(pos) < 2
            error('compute_network_localization:invalidPosition', ...
                'Platform %d position must be a numeric vector with at least 2 elements [lat, lon] or [x, y].', i);
        end
    end

    %% Validate topology-specific requirements
    validate_topology(network_config);

    %% Number of detecting platforms
    P = length(detections);

    %% Step 1: Compute TDOA matrix
    tdoa_matrix = compute_tdoa(detections, atm_profile);

    %% Step 2: Compute bearings from each platform
    bearings = zeros(P, 1);
    for i = 1:P
        bearings(i) = detections(i).bearing;
    end

    %% Step 3: Attempt localization based on number of detecting platforms
    source_estimate = [NaN, NaN];
    error_ellipse = struct('semi_major_km', NaN, 'semi_minor_km', NaN, 'orientation_deg', NaN);
    localization_success = false; %#ok<NASGU>
    method_used = 'bearing_only'; %#ok<NASGU>

    if P >= 3
        % Attempt TDOA multilateration
        loc_result = multilaterate(tdoa_matrix, detections, atm_profile);

        % Compute error ellipse using standalone compute_error_ellipse
        % (handles both convergence failure and threshold checking)
        ellipse_result = compute_error_ellipse(detections, loc_result, network_config);

        if loc_result.success && ~ellipse_result.localization_failed
            % Multilateration converged and error within threshold
            source_estimate = loc_result.source_position;
            error_ellipse.semi_major_km = ellipse_result.semi_major_km;
            error_ellipse.semi_minor_km = ellipse_result.semi_minor_km;
            error_ellipse.orientation_deg = ellipse_result.orientation_deg;
            localization_success = true;
            method_used = 'tdoa_multilateration';
        else
            % Multilateration failed to converge OR error ellipse exceeds threshold
            % Fall back to bearing-only reporting (Req 5.8)
            localization_success = false;
            method_used = 'bearing_only';
            source_estimate = [NaN, NaN];
            error_ellipse = struct('semi_major_km', NaN, ...
                'semi_minor_km', NaN, 'orientation_deg', NaN);
        end

    elseif P == 2
        % Attempt bearing intersection (requires crossing angle >= 15 degrees)
        intersection = bearing_intersection( ...
            detections(1).position, bearings(1), ...
            detections(2).position, bearings(2));

        if intersection.success
            source_estimate = intersection.source_position;
            localization_success = true;
            method_used = 'bearing_intersection';

            % For 2-platform case, use bearing-based error estimation
            % (the standalone compute_error_ellipse requires >= 3 platforms
            % for the TDOA Jacobian approach)
            error_ellipse = compute_bearing_intersection_error( ...
                detections, source_estimate, network_config);

            % Check if error exceeds threshold
            if error_ellipse.semi_major_km > network_config.max_error_km
                localization_success = false;
            end
        else
            % Crossing angle too shallow - bearing only
            localization_success = false;
            method_used = 'bearing_only';
        end

    else
        % Single platform: bearing-only reporting
        localization_success = false;
        method_used = 'bearing_only';
    end

    %% Assemble output
    network_result.source_estimate = source_estimate;
    network_result.error_ellipse = error_ellipse;
    network_result.tdoa_matrix = tdoa_matrix;
    network_result.bearings = bearings;
    network_result.localization_success = localization_success;
    network_result.method_used = method_used;

end


function error_ellipse = compute_bearing_intersection_error(detections, source_estimate, network_config)
% COMPUTE_BEARING_INTERSECTION_ERROR Estimates error ellipse for 2-platform bearing intersection
%
% For 2-platform bearing intersection, estimates the error ellipse from
% bearing uncertainty (SNR-based) and intersection geometry. The error is
% elongated along the bisector of the two bearing lines, with the semi-major
% axis determined by the crossing angle and range.
%
% Input:
%   detections       - struct array (2 elements) with .position, .snr_dB, .bearing
%   source_estimate  - [x, y] km
%   network_config   - struct with .sound_speed_uncertainty_km_s
%
% Output:
%   error_ellipse (struct): .semi_major_km, .semi_minor_km, .orientation_deg

    % Extract platform positions
    pos1 = detections(1).position(1:2);
    pos2 = detections(2).position(1:2);
    snr1 = detections(1).snr_dB;
    snr2 = detections(2).snr_dB;

    % Compute ranges from each platform to source
    r1 = norm(source_estimate - pos1);
    r2 = norm(source_estimate - pos2);
    r1 = max(r1, 1e-6);
    r2 = max(r2, 1e-6);

    % Bearing uncertainty (degrees) derived from SNR
    % Higher SNR = lower bearing error. Approximate: sigma_bearing ~ 5 / sqrt(SNR_linear)
    snr_lin1 = max(1, 10^(snr1/10));
    snr_lin2 = max(1, 10^(snr2/10));
    sigma_bear1_deg = 5 / sqrt(snr_lin1);
    sigma_bear2_deg = 5 / sqrt(snr_lin2);

    % Convert bearing uncertainties to cross-range errors at the source (km)
    sigma_cross1 = r1 * tand(sigma_bear1_deg);
    sigma_cross2 = r2 * tand(sigma_bear2_deg);

    % Sound speed uncertainty contribution to along-range error
    sigma_v = network_config.sound_speed_uncertainty_km_s;
    nominal_speed = 0.300;  % km/s
    sigma_along1 = r1 * (sigma_v / nominal_speed);
    sigma_along2 = r2 * (sigma_v / nominal_speed);

    % Compute crossing angle between the two bearing lines
    % Vectors from platforms to source
    v1 = source_estimate - pos1;
    v2 = source_estimate - pos2;
    % Crossing angle from dot product
    cos_angle = dot(v1, v2) / (norm(v1) * norm(v2));
    cos_angle = max(-1, min(1, cos_angle));
    crossing_angle = acosd(abs(cos_angle));
    crossing_angle = max(crossing_angle, 1);  % Prevent division by zero

    % Error scaling: narrower crossing angle inflates the error
    geometry_factor = 1 / sind(crossing_angle);

    % Combine uncertainties
    sigma_major = geometry_factor * sqrt(sigma_cross1^2 + sigma_cross2^2 + ...
        sigma_along1^2 + sigma_along2^2) / 2;
    sigma_minor = sqrt(sigma_cross1^2 + sigma_cross2^2) / 2;

    % Ensure semi_major >= semi_minor
    if sigma_minor > sigma_major
        temp = sigma_major;
        sigma_major = sigma_minor;
        sigma_minor = temp;
    end

    % Orientation: along the bisector of the two platform-to-source directions
    bisector = (v1 / norm(v1) + v2 / norm(v2));
    if norm(bisector) < 1e-10
        orientation_deg = 0;
    else
        orientation_deg = mod(atan2d(bisector(1), bisector(2)), 180);
    end

    error_ellipse.semi_major_km = sigma_major;
    error_ellipse.semi_minor_km = sigma_minor;
    error_ellipse.orientation_deg = orientation_deg;

end


function validate_topology(network_config)
% VALIDATE_TOPOLOGY Enforces topology-specific constraints
%
% Hub-and-spoke: spoke-to-hub ratio >= 2, spokes are zero-pressure, hubs super-pressure
% Swarm: all zero-pressure, identical sensor/platform params, minimum 4 platforms
% Mesh (high-end): all super-pressure with full AMBA-1 suite

    topology = network_config.topology;
    platforms = network_config.platforms;
    num_platforms = length(platforms);

    switch topology
        case 'hub_spoke'
            % Count hubs (super_pressure) and spokes (zero_pressure)
            num_hubs = 0;
            num_spokes = 0;
            for i = 1:num_platforms
                if isfield(platforms(i), 'type')
                    if strcmp(platforms(i).type, 'super_pressure')
                        num_hubs = num_hubs + 1;
                    elseif strcmp(platforms(i).type, 'zero_pressure')
                        num_spokes = num_spokes + 1;
                    else
                        error('compute_network_localization:invalidTopology', ...
                            'hub_spoke topology: platform type must be ''zero_pressure'' (spoke) or ''super_pressure'' (hub). Got: %s', ...
                            platforms(i).type);
                    end
                else
                    error('compute_network_localization:invalidTopology', ...
                        'hub_spoke topology: each platform must have a .type field.');
                end
            end

            if num_hubs < 1
                error('compute_network_localization:invalidTopology', ...
                    'hub_spoke topology requires at least 1 hub (super_pressure) platform.');
            end

            % Spoke-to-hub ratio must be >= 2
            spoke_to_hub_ratio = num_spokes / num_hubs;
            if spoke_to_hub_ratio < 2
                error('compute_network_localization:invalidTopology', ...
                    'hub_spoke topology requires spoke-to-hub ratio >= 2. Got: %.1f (%d spokes, %d hubs)', ...
                    spoke_to_hub_ratio, num_spokes, num_hubs);
            end

        case 'swarm'
            % Minimum 4 platforms
            if num_platforms < 4
                error('compute_network_localization:invalidTopology', ...
                    'swarm topology requires minimum 4 platforms. Got: %d', num_platforms);
            end

            % All must be zero-pressure
            for i = 1:num_platforms
                if isfield(platforms(i), 'type')
                    if ~strcmp(platforms(i).type, 'zero_pressure')
                        error('compute_network_localization:invalidTopology', ...
                            'swarm topology requires all platforms to be zero_pressure. Platform %d is: %s', ...
                            i, platforms(i).type);
                    end
                else
                    error('compute_network_localization:invalidTopology', ...
                        'swarm topology: each platform must have a .type field.');
                end
            end

            % All platforms must have identical sensor_config and platform params
            % (Requirement 10.3: identical sensor/platform params)
            if isfield(platforms(1), 'sensor_config')
                ref_sensor = platforms(1).sensor_config;
                for i = 2:num_platforms
                    if ~isfield(platforms(i), 'sensor_config')
                        error('compute_network_localization:invalidTopology', ...
                            'swarm topology: all platforms must have sensor_config. Platform %d is missing it.', i);
                    end
                    if ~isequal(platforms(i).sensor_config, ref_sensor)
                        error('compute_network_localization:invalidTopology', ...
                            'swarm topology requires identical sensor_config across all platforms. Platform %d differs from platform 1.', i);
                    end
                end
            end

            % Verify identical platform params (altitude, pendulum_freq, etc.)
            platform_param_fields = {'altitude_km', 'pendulum_freq', 'pendulum_amp', ...
                'wind_noise_rms', 'spin_freq', 'spin_amp'};
            for f_idx = 1:length(platform_param_fields)
                fname = platform_param_fields{f_idx};
                if isfield(platforms(1), fname)
                    ref_val = platforms(1).(fname);
                    for i = 2:num_platforms
                        if isfield(platforms(i), fname)
                            if platforms(i).(fname) ~= ref_val
                                error('compute_network_localization:invalidTopology', ...
                                    'swarm topology requires identical platform params. Platform %d field ''%s'' (%.6g) differs from platform 1 (%.6g).', ...
                                    i, fname, platforms(i).(fname), ref_val);
                            end
                        end
                    end
                end
            end

        case 'mesh'
            % High-end: all super-pressure with full AMBA-1 suite
            for i = 1:num_platforms
                if isfield(platforms(i), 'type')
                    if ~strcmp(platforms(i).type, 'super_pressure')
                        error('compute_network_localization:invalidTopology', ...
                            'mesh (high-end) topology requires all platforms to be super_pressure. Platform %d is: %s', ...
                            i, platforms(i).type);
                    end
                else
                    error('compute_network_localization:invalidTopology', ...
                        'mesh topology: each platform must have a .type field.');
                end

                % Validate full AMBA-1 sensor suite is present (Requirement 10.7)
                if ~isfield(platforms(i), 'sensor_config')
                    error('compute_network_localization:invalidTopology', ...
                        'mesh (high-end) topology requires full AMBA-1 sensor suite. Platform %d is missing sensor_config.', i);
                end
                sc = platforms(i).sensor_config;
                % Check for required AMBA-1 fields
                required_amba1_fields = {'freq_low', 'freq_high', 'num_channels', 'adc_bits', 'noise_floor_Pa'};
                for f_idx = 1:length(required_amba1_fields)
                    if ~isfield(sc, required_amba1_fields{f_idx})
                        error('compute_network_localization:invalidTopology', ...
                            'mesh (high-end) topology requires full AMBA-1 suite. Platform %d sensor_config missing field: %s', ...
                            i, required_amba1_fields{f_idx});
                    end
                end
            end

        otherwise
            error('compute_network_localization:invalidTopology', ...
                'Unknown topology: %s', topology);
    end

end



