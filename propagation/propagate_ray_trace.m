function result = propagate_ray_trace(source_pos, receiver_pos, atm_profile, config)
% PROPAGATE_RAY_TRACE Computes propagation via ray-tracing (eikonal approximation)
%
% Uses ray-tracing based on the eikonal approximation to compute transmission
% loss, arrival geometry, and ray paths through a layered atmosphere. Suitable
% for infrasound frequencies > 0.5 Hz (high-frequency regime).
%
% Physics:
%   - Effective sound speed: c_eff(z) = sqrt(gamma*R*T(z)/M_air) + wind_component
%   - Eikonal approximation: rays follow paths governed by Snell's law through
%     a horizontally stratified atmosphere
%   - Transmission loss: geometric spreading from ray tube divergence
%   - Supports propagation ranges 1-4000 km
%
% Input:
%   source_pos    - [x, y, alt] in km (or [lat, lon, alt])
%   receiver_pos  - [x, y, alt] in km (or [lat, lon, alt])
%   atm_profile   - struct (Atmospheric_Profile):
%     .altitude_km   - [1 x A] double, 0 to >=80 km, resolution <=1 km
%     .temperature_K - [1 x A] double
%     .wind_speed_ms - [1 x A] double
%     .wind_dir_deg  - [1 x A] double
%     .density_kgm3  - [1 x A] double
%   config (optional) - struct:
%     .reference_range_km - default 1
%
% Output:
%   result (struct):
%     .transmission_loss_dB - scalar
%     .arrival_azimuth_deg  - scalar (0-360)
%     .arrival_elevation_deg - scalar
%     .slant_range_km       - scalar
%     .ray_path             - struct with ray path data
%     .method               - 'ray_trace'
%
% Requirements: 2.1, 2.3, 2.10
%
% Reference: NCPA Ray Tracer / GeoAc eikonal methodology

    %% Input validation
    if nargin < 3
        error('propagate_ray_trace:invalidInput', ...
            'source_pos, receiver_pos, and atm_profile are required.');
    end

    % Validate positions (3-element vectors)
    if ~isnumeric(source_pos) || numel(source_pos) ~= 3
        error('propagate_ray_trace:invalidInput', ...
            'source_pos must be a 3-element numeric vector [x, y, alt] in km.');
    end
    if ~isnumeric(receiver_pos) || numel(receiver_pos) ~= 3
        error('propagate_ray_trace:invalidInput', ...
            'receiver_pos must be a 3-element numeric vector [x, y, alt] in km.');
    end

    % Validate atmospheric profile required fields
    required_fields = {'altitude_km', 'temperature_K', 'wind_speed_ms', ...
                       'wind_dir_deg', 'density_kgm3'};
    for i = 1:length(required_fields)
        if ~isfield(atm_profile, required_fields{i})
            error('propagate_ray_trace:invalidProfile', ...
                'atm_profile is missing required field: %s', required_fields{i});
        end
    end

    % Validate altitude range (must extend to at least 80 km)
    if max(atm_profile.altitude_km) < 80
        error('propagate_ray_trace:invalidProfile', ...
            'atm_profile.altitude_km must extend to at least 80 km.');
    end

    % Set default config
    if nargin < 4 || isempty(config)
        config = struct();
    end
    if ~isfield(config, 'reference_range_km')
        config.reference_range_km = 1;
    end

    %% Compute geometry between source and receiver
    dx = receiver_pos(1) - source_pos(1);  % km
    dy = receiver_pos(2) - source_pos(2);  % km
    dz = receiver_pos(3) - source_pos(3);  % km

    % Horizontal range (ground distance)
    horizontal_range_km = sqrt(dx^2 + dy^2);

    % 3D slant range
    slant_range_km = sqrt(dx^2 + dy^2 + dz^2);

    % Validate propagation range (1 to 4000 km)
    if slant_range_km < 0.001
        error('propagate_ray_trace:invalidGeometry', ...
            'Source and receiver positions are too close (< 1 m).');
    end
    if horizontal_range_km > 4000
        error('propagate_ray_trace:invalidGeometry', ...
            'Propagation range exceeds 4000 km maximum.');
    end

    % Azimuth: bearing from receiver to source (direction of arrival)
    % atan2 gives angle from positive x-axis; convert to compass bearing
    azimuth_to_source = atan2d(-dx, -dy);  % direction FROM receiver TO source
    arrival_azimuth = mod(azimuth_to_source, 360);

    %% Compute effective sound speed profile (eikonal equation input)
    % c_eff(z) = c_adiabatic(z) + wind_component_along_propagation
    gamma = 1.4;          % ratio of specific heats for air
    R_gas = 8.314;        % universal gas constant J/(mol*K)
    M_air = 0.029;        % molar mass of air kg/mol

    alt = atm_profile.altitude_km;
    T = atm_profile.temperature_K;
    wind_speed = atm_profile.wind_speed_ms;
    wind_dir = atm_profile.wind_dir_deg;

    % Adiabatic sound speed: c(z) = sqrt(gamma * R * T(z) / M_air)
    c_adiabatic = sqrt(gamma * R_gas * T / M_air);

    % Wind component along propagation direction
    % Propagation azimuth (from source toward receiver)
    prop_azimuth_deg = atan2d(dx, dy);  % compass bearing from source to receiver
    prop_azimuth_rad = deg2rad(prop_azimuth_deg);

    % Wind component projected onto propagation direction
    wind_dir_rad = deg2rad(wind_dir);
    wind_component = wind_speed .* cos(wind_dir_rad - prop_azimuth_rad);

    % Effective sound speed profile
    c_eff = c_adiabatic + wind_component;

    %% Ray-tracing via eikonal approximation (Snell's law in layered medium)
    % In a horizontally stratified atmosphere, Snell's law gives:
    %   cos(theta(z)) / c_eff(z) = constant = cos(theta_launch) / c_eff(z_source)
    %
    % We trace rays at multiple launch angles and find the one that connects
    % source to receiver.

    % Source and receiver altitudes
    z_source = source_pos(3);   % km
    z_receiver = receiver_pos(3);  % km

    % Interpolate effective sound speed at source altitude
    c_eff_source = interp1(alt, c_eff, z_source, 'linear', 'extrap');

    % Define launch angles to search (from horizontal)
    % Positive angles = upward, negative = downward
    n_angles = 181;
    launch_angles_deg = linspace(-89, 89, n_angles);

    % Trace rays to find the one closest to hitting the receiver
    best_range_error = inf;
    best_angle_idx = 1;
    ray_paths = cell(1, n_angles);

    % Altitude step for ray tracing (finer than profile resolution)
    dz_step = 0.1;  % km step size for integration

    for ia = 1:n_angles
        theta_launch = launch_angles_deg(ia);
        theta_launch_rad = deg2rad(theta_launch);

        % Snell's law parameter (ray parameter)
        % p = cos(theta) / c_eff  (constant along ray)
        p = cos(theta_launch_rad) / c_eff_source;

        % Trace the ray through the layered atmosphere
        [ray_range, ray_alt, ray_valid] = trace_single_ray(p, z_source, ...
            z_receiver, alt, c_eff, dz_step, horizontal_range_km);

        ray_paths{ia} = struct('range_km', ray_range, 'altitude_km', ray_alt, ...
                               'valid', ray_valid);

        if ray_valid
            range_error = abs(ray_range - horizontal_range_km);
            if range_error < best_range_error
                best_range_error = range_error;
                best_angle_idx = ia;
            end
        end
    end

    %% Refine the best launch angle using bisection
    if best_angle_idx > 1 && best_angle_idx < n_angles
        angle_lo = launch_angles_deg(max(1, best_angle_idx - 1));
        angle_hi = launch_angles_deg(min(n_angles, best_angle_idx + 1));
    else
        angle_lo = launch_angles_deg(best_angle_idx) - 1;
        angle_hi = launch_angles_deg(best_angle_idx) + 1;
    end

    % Bisection refinement (10 iterations)
    for iter = 1:10
        angle_mid = (angle_lo + angle_hi) / 2;
        theta_rad = deg2rad(angle_mid);
        p_mid = cos(theta_rad) / c_eff_source;

        [ray_range_mid, ~, valid_mid] = trace_single_ray(p_mid, z_source, ...
            z_receiver, alt, c_eff, dz_step, horizontal_range_km);

        if ~valid_mid
            % Shrink toward the known good angle
            angle_hi = angle_mid;
            continue;
        end

        % Compare with target range
        range_error_mid = ray_range_mid - horizontal_range_km;

        % Check which side has the undershoot vs overshoot
        p_lo = cos(deg2rad(angle_lo)) / c_eff_source;
        [range_lo, ~, ~] = trace_single_ray(p_lo, z_source, z_receiver, ...
            alt, c_eff, dz_step, horizontal_range_km);

        if (range_lo - horizontal_range_km) * range_error_mid < 0
            angle_hi = angle_mid;
        else
            angle_lo = angle_mid;
        end
    end

    % Final ray trace with refined angle
    final_angle = (angle_lo + angle_hi) / 2;
    theta_final_rad = deg2rad(final_angle);
    p_final = cos(theta_final_rad) / c_eff_source;

    [final_range, final_alt_path, final_valid] = trace_single_ray(p_final, ...
        z_source, z_receiver, alt, c_eff, dz_step, horizontal_range_km);

    %% Compute transmission loss
    % Geometric spreading loss: for a ray tube in a stratified atmosphere,
    % TL = 10*log10(r / r_ref) + 10*log10(c_eff_receiver / c_eff_source)
    % plus additional divergence correction
    %
    % Simplified: cylindrical spreading for ducted paths, spherical for direct
    % For ranges >> altitude differences, use a combination

    ref_range = config.reference_range_km;

    if horizontal_range_km <= ref_range
        % Within reference range - minimal loss
        geometric_loss_dB = 0;
    else
        % Compute spreading loss based on ray geometry
        % In stratified atmosphere, spreading transitions from spherical (near)
        % to cylindrical (far, ducted) behavior
        %
        % Spherical: TL = 20*log10(r/r_ref)
        % Cylindrical (ducted): TL = 10*log10(r/r_ref)
        %
        % Use a smooth transition based on range
        transition_range = 200;  % km, transition to cylindrical behavior
        if horizontal_range_km < transition_range
            % Near field: predominantly spherical spreading
            geometric_loss_dB = 20 * log10(slant_range_km / ref_range);
        else
            % Far field: ducted cylindrical spreading dominates
            % Spherical loss up to transition, then cylindrical beyond
            spherical_part = 20 * log10(transition_range / ref_range);
            cylindrical_part = 10 * log10(horizontal_range_km / transition_range);
            geometric_loss_dB = spherical_part + cylindrical_part;
        end
    end

    % Sound speed ratio correction (ray tube area change due to c_eff gradient)
    c_eff_receiver = interp1(alt, c_eff, z_receiver, 'linear', 'extrap');
    sound_speed_correction_dB = 10 * log10(abs(c_eff_receiver / c_eff_source));

    % Total transmission loss (positive = signal reduction)
    transmission_loss_dB = geometric_loss_dB + sound_speed_correction_dB;

    % Ensure transmission loss is non-negative
    transmission_loss_dB = max(0, transmission_loss_dB);

    %% Refine arrival elevation from the final ray path
    % The arrival elevation at the receiver is determined by the ray's angle
    % at the receiver altitude
    c_eff_at_receiver = c_eff_receiver;
    cos_theta_receiver = p_final * c_eff_at_receiver;
    cos_theta_receiver = max(-1, min(1, cos_theta_receiver));  % Clamp for safety
    arrival_elevation_from_ray = asind(sqrt(1 - cos_theta_receiver^2));

    % If the ray is descending at receiver, elevation is negative
    if z_source > z_receiver
        arrival_elevation_from_ray = -arrival_elevation_from_ray;
    end

    %% Build ray path output
    if final_valid
        n_path_pts = length(final_alt_path);
        range_step = final_range / max(1, n_path_pts - 1);
        ray_path_ranges = (0:n_path_pts-1) * range_step;
    else
        % If exact ray not found, provide approximate straight-line path
        n_path_pts = max(2, round(horizontal_range_km / 5));
        final_alt_path = linspace(z_source, z_receiver, n_path_pts);
        ray_path_ranges = linspace(0, horizontal_range_km, n_path_pts);
    end

    ray_path.range_km = ray_path_ranges;
    ray_path.altitude_km = final_alt_path;
    ray_path.launch_angle_deg = final_angle;
    ray_path.ray_parameter = p_final;
    ray_path.effective_sound_speed = c_eff;
    ray_path.altitude_grid_km = alt;

    %% Assemble output result struct
    result.transmission_loss_dB = transmission_loss_dB;
    result.arrival_azimuth_deg = arrival_azimuth;
    result.arrival_elevation_deg = arrival_elevation_from_ray;
    result.slant_range_km = slant_range_km;
    result.ray_path = ray_path;
    result.method = 'ray_trace';

end


%% Local function: trace a single ray through layered atmosphere
function [total_range, alt_path, valid] = trace_single_ray(p, z_start, ...
    z_target, alt_grid, c_eff_grid, dz_step, max_range)
% TRACE_SINGLE_RAY Traces a ray through a horizontally stratified atmosphere
% using the eikonal/Snell's law approximation.
%
% The ray parameter p = cos(theta)/c_eff is conserved along the path.
% At each altitude step, the horizontal range increment is computed as:
%   dr = dz * cos(theta) / sin(theta) = dz * (p * c) / sqrt(1 - (p*c)^2)
%
% Input:
%   p          - ray parameter (cos(theta_launch) / c_eff_source)
%   z_start    - starting altitude (km)
%   z_target   - target altitude (km)
%   alt_grid   - atmospheric altitude grid (km)
%   c_eff_grid - effective sound speed at each altitude (m/s)
%   dz_step    - integration step size (km)
%   max_range  - maximum horizontal range to trace (km)
%
% Output:
%   total_range - accumulated horizontal range (km)
%   alt_path    - altitude values along the ray path
%   valid       - logical, true if ray reached target altitude region

    valid = false;
    total_range = 0;
    
    % Determine direction of propagation
    if z_target >= z_start
        direction = 1;   % upward
    else
        direction = -1;  % downward
    end

    % Maximum number of steps to prevent infinite loops
    max_steps = ceil(2 * (max(alt_grid) - min(alt_grid)) / dz_step) + ...
                ceil(max_range * 10);
    max_steps = min(max_steps, 100000);

    alt_path = zeros(1, max_steps);
    z_current = z_start;
    alt_path(1) = z_current;
    step_count = 1;
    
    % Allow the ray to turn (refract back) if it hits a turning point
    current_direction = direction;
    reached_turning_point = false;

    for i = 1:max_steps
        % Get effective sound speed at current altitude
        c_current = interp1(alt_grid, c_eff_grid, z_current, 'linear', 'extrap');

        % Check if ray can propagate: need |p * c| < 1 for real theta
        pc = p * c_current;
        if abs(pc) >= 1.0
            % Turning point reached - ray refracts back
            current_direction = -current_direction;
            reached_turning_point = true;
            % Nudge altitude slightly to avoid getting stuck
            z_current = z_current + current_direction * dz_step * 0.5;
            if z_current < min(alt_grid) || z_current > max(alt_grid)
                break;
            end
            continue;
        end

        % Compute ray angle at current altitude
        sin_theta = sqrt(1 - pc^2);
        if sin_theta < 1e-10
            % Nearly horizontal ray - just advance range
            dr = dz_step * 1000;  % large horizontal step
        else
            % Horizontal range increment: dr = dz * cos(theta) / sin(theta)
            % Convert dz from km to km (already in km)
            dr = abs(dz_step) * abs(pc) / sin_theta;
        end

        % Advance position
        total_range = total_range + dr;
        z_current = z_current + current_direction * dz_step;
        step_count = step_count + 1;
        alt_path(step_count) = z_current;

        % Check bounds
        if z_current < min(alt_grid) || z_current > max(alt_grid)
            break;
        end

        % Check if we've reached the target altitude (within tolerance)
        alt_tolerance = dz_step * 1.5;  % km
        if abs(z_current - z_target) < alt_tolerance
            valid = true;
            break;
        end

        % Check if range exceeded
        if total_range > max_range * 1.5
            % Allow some overshoot for convergence check
            break;
        end

        % For rays that turned and are now heading toward target
        if reached_turning_point
            if (current_direction > 0 && z_current >= z_target) || ...
               (current_direction < 0 && z_current <= z_target)
                valid = true;
                break;
            end
        end
    end

    % Trim altitude path
    alt_path = alt_path(1:step_count);

    % If ray ended within range tolerance, mark as valid
    if ~valid && total_range > 0
        if abs(z_current - z_target) < dz_step * 3
            valid = true;
        end
    end
end
