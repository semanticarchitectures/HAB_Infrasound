function zones = identify_zones(source_pos, atm_profile, config)
% IDENTIFY_ZONES Identifies shadow and caustic zones from ray-tracing analysis.
%
% Analyzes a fan of rays launched from the source at multiple azimuths and
% elevation angles, then identifies gaps (shadow zones) and convergence
% regions (caustic zones) in the ray landing pattern at receiver altitude.
%
% Physics:
%   - Shadow zones: regions where no ray paths from the source arrive
%     (gaps between ray bundles at receiver altitude)
%   - Caustic zones: regions where ray paths converge (high ray density
%     producing pressure amplification)
%   - Uses eikonal approximation ray-tracing through the atmospheric profile
%
% Input:
%   source_pos    - [x, y, alt] in km
%   atm_profile   - struct (Atmospheric_Profile) with fields:
%                   .altitude_km, .temperature_K, .wind_speed_ms, .wind_dir_deg
%   config (optional):
%     .max_range_km        - maximum range to analyze (default 1000)
%     .azimuth_range_deg   - [start, end] azimuths (default [0, 360])
%     .azimuth_step_deg    - resolution (default 5)
%     .elevation_range_deg - launch angles (default [-45, 45])
%     .receiver_altitude_km - altitude of receivers (default 20)
%
% Output:
%   zones (struct):
%     .shadow_zones  - struct array with .range_start_km, .range_end_km,
%                      .azimuth_start_deg, .azimuth_end_deg
%     .caustic_zones - struct array with same fields
%     .method        - 'ray_trace_zone_analysis'
%
% Reference: Eikonal approximation, geometric acoustics
% Model: Ray-tracing (GeoAc-style) for shadow/caustic zone prediction
%
% Requirements: 2.7

    % Validate inputs
    if nargin < 2
        error('identify_zones:invalidInput', ...
            'source_pos and atm_profile are required.');
    end

    if ~isnumeric(source_pos) || numel(source_pos) ~= 3
        error('identify_zones:invalidInput', ...
            'source_pos must be [x, y, alt] in km.');
    end

    % Apply default configuration
    if nargin < 3 || isempty(config)
        config = struct();
    end

    if ~isfield(config, 'max_range_km')
        config.max_range_km = 1000;
    end
    if ~isfield(config, 'azimuth_range_deg')
        config.azimuth_range_deg = [0, 360];
    end
    if ~isfield(config, 'azimuth_step_deg')
        config.azimuth_step_deg = 5;
    end
    if ~isfield(config, 'elevation_range_deg')
        config.elevation_range_deg = [-45, 45];
    end
    if ~isfield(config, 'receiver_altitude_km')
        config.receiver_altitude_km = 20;
    end

    % Extract configuration
    max_range = config.max_range_km;
    az_range = config.azimuth_range_deg;
    az_step = config.azimuth_step_deg;
    elev_range = config.elevation_range_deg;
    receiver_alt = config.receiver_altitude_km;
    source_alt = source_pos(3);

    % Build azimuth vector
    azimuths = az_range(1):az_step:az_range(2);
    if azimuths(end) == 360 && azimuths(1) == 0
        azimuths = azimuths(1:end-1);  % Avoid duplicate at 360/0
    end
    num_azimuths = length(azimuths);

    % Build elevation angle vector (finer resolution for better zone detection)
    elev_step = 1.0;  % 1 degree steps for launch elevation
    elevations = elev_range(1):elev_step:elev_range(2);

    % Compute effective sound speed profile: c_eff(z) = c(z) + wind_component
    alt_grid = atm_profile.altitude_km;
    temp_grid = atm_profile.temperature_K;
    wind_speed = atm_profile.wind_speed_ms;
    wind_dir = atm_profile.wind_dir_deg;

    % Sound speed from temperature: c = sqrt(gamma * R * T)
    gamma = 1.4;
    R_air = 287.05;  % J/(kg*K)
    c_sound = sqrt(gamma * R_air * temp_grid);  % m/s

    % Initialize shadow and caustic zone storage
    shadow_zones = [];
    caustic_zones = [];

    % For each azimuth, trace ray fan and identify landing ranges
    for az_idx = 1:num_azimuths
        az = azimuths(az_idx);

        % Compute wind component along this azimuth direction
        % wind_component = wind_speed * cos(wind_dir - azimuth)
        wind_component = wind_speed .* cosd(wind_dir - az);

        % Effective sound speed along this azimuth
        c_eff = c_sound + wind_component;

        % Trace rays at all elevation angles, record landing ranges
        landing_ranges = trace_ray_fan(source_alt, receiver_alt, ...
            elevations, alt_grid, c_eff, max_range);

        % Sort landing ranges and identify shadow/caustic zones
        valid_mask = ~isnan(landing_ranges) & landing_ranges > 0 & ...
                     landing_ranges <= max_range;
        valid_ranges = sort(landing_ranges(valid_mask));

        if length(valid_ranges) < 2
            continue;
        end

        % Identify shadow zones: gaps in landing range pattern
        % A gap larger than the expected ray spacing indicates a shadow zone
        range_diffs = diff(valid_ranges);
        median_spacing = median(range_diffs);
        shadow_threshold = max(5 * median_spacing, 20);  % At least 20 km gap

        for g = 1:length(range_diffs)
            if range_diffs(g) > shadow_threshold
                sz.range_start_km = valid_ranges(g);
                sz.range_end_km = valid_ranges(g + 1);
                sz.azimuth_start_deg = az;
                sz.azimuth_end_deg = az + az_step;
                if isempty(shadow_zones)
                    shadow_zones = sz;
                else
                    shadow_zones(end + 1) = sz; %#ok<AGROW>
                end
            end
        end

        % Identify caustic zones: convergence in landing range pattern
        % Multiple rays landing within a small range interval
        caustic_threshold = max(0.2 * median_spacing, 2);  % Tight clustering

        for g = 1:length(range_diffs)
            if range_diffs(g) < caustic_threshold && range_diffs(g) > 0
                cz.range_start_km = valid_ranges(g);
                cz.range_end_km = valid_ranges(g + 1);
                cz.azimuth_start_deg = az;
                cz.azimuth_end_deg = az + az_step;
                if isempty(caustic_zones)
                    caustic_zones = cz;
                else
                    caustic_zones(end + 1) = cz; %#ok<AGROW>
                end
            end
        end
    end

    % Merge adjacent shadow zones at same azimuth
    shadow_zones = merge_adjacent_zones(shadow_zones);
    caustic_zones = merge_adjacent_zones(caustic_zones);

    % Ensure output struct arrays have correct fields even if empty
    if isempty(shadow_zones)
        shadow_zones = struct('range_start_km', {}, 'range_end_km', {}, ...
            'azimuth_start_deg', {}, 'azimuth_end_deg', {});
    end
    if isempty(caustic_zones)
        caustic_zones = struct('range_start_km', {}, 'range_end_km', {}, ...
            'azimuth_start_deg', {}, 'azimuth_end_deg', {});
    end

    % Build output
    zones.shadow_zones = shadow_zones;
    zones.caustic_zones = caustic_zones;
    zones.method = 'ray_trace_zone_analysis';

end


function landing_ranges = trace_ray_fan(source_alt, receiver_alt, elevations, ...
    alt_grid, c_eff, max_range)
% TRACE_RAY_FAN Traces rays at multiple launch elevations through the atmosphere.
%
% Uses the eikonal approximation to trace each ray through layers of the
% atmosphere, computing the horizontal range at which each ray crosses the
% receiver altitude.
%
% Returns NaN for rays that never reach receiver altitude within max_range.

    num_rays = length(elevations);
    landing_ranges = nan(1, num_rays);

    % Altitude step for ray integration
    dz = alt_grid(2) - alt_grid(1);  % Typically 1 km

    for r = 1:num_rays
        elev_deg = elevations(r);

        % Skip purely horizontal rays (would never change altitude)
        if abs(elev_deg) < 0.1
            continue;
        end

        % Initial ray parameter (Snell's law in stratified medium)
        % p = cos(theta) / c at launch altitude
        % theta is angle from vertical => theta = 90 - elevation
        theta_launch = 90 - elev_deg;  % angle from vertical in degrees
        if theta_launch <= 0 || theta_launch >= 180
            continue;
        end

        % Find source altitude index
        src_idx = find_nearest_idx(alt_grid, source_alt);
        c_source = c_eff(src_idx);

        % Ray parameter (Snell's law constant): p = sin(theta_from_horizontal) / c
        % Using horizontal angle: cos(theta_from_vertical) / c = sin(elev) / c
        % Actually: ray parameter p = cos(inclination_from_horizontal) / c
        %   where inclination_from_horizontal = elevation angle
        % Snell's law: cos(theta_h) / c = const along ray
        % theta_h = angle from horizontal
        p = cosd(elev_deg) / c_source;

        % Trace ray through atmosphere
        horizontal_range = 0;  % km
        current_alt = source_alt;

        % Determine initial direction (up or down)
        if elev_deg > 0
            direction = 1;   % Upward
        else
            direction = -1;  % Downward
        end

        % Integration loop (step through altitude layers)
        max_steps = 5000;
        crossed_receiver = false;

        for step = 1:max_steps
            % Next altitude
            next_alt = current_alt + direction * dz;

            % Check bounds
            if next_alt < 0 || next_alt > alt_grid(end)
                % Ray hit ground or escaped atmosphere
                break;
            end

            % Get sound speed at current and next altitude
            c_current = interp1(alt_grid, c_eff, current_alt, 'linear', 'extrap');
            c_next = interp1(alt_grid, c_eff, next_alt, 'linear', 'extrap');

            % Check for turning point: cos(theta) = p * c
            cos_theta_next = p * c_next;
            if abs(cos_theta_next) >= 1.0
                % Turning point reached — ray refracts back
                direction = -direction;
                next_alt = current_alt + direction * dz;

                if next_alt < 0 || next_alt > alt_grid(end)
                    break;
                end
                c_next = interp1(alt_grid, c_eff, next_alt, 'linear', 'extrap');
                cos_theta_next = p * c_next;
                if abs(cos_theta_next) >= 1.0
                    break;  % Cannot propagate further
                end
            end

            % Horizontal range increment: dr = dz * tan(theta) = dz * cos(theta) / sin(theta)
            % sin(theta) = sqrt(1 - cos^2(theta)), where theta is from horizontal
            cos_theta_avg = p * (c_current + c_next) / 2;
            cos_theta_avg = min(max(cos_theta_avg, -0.9999), 0.9999);
            sin_theta_avg = sqrt(1 - cos_theta_avg^2);

            if sin_theta_avg < 1e-6
                % Nearly vertical ray
                dr = 0;
            else
                dr = dz * cos_theta_avg / sin_theta_avg;
            end

            horizontal_range = horizontal_range + abs(dr);

            % Check if ray crossed receiver altitude
            if (direction > 0 && current_alt < receiver_alt && next_alt >= receiver_alt) || ...
               (direction < 0 && current_alt > receiver_alt && next_alt <= receiver_alt)
                crossed_receiver = true;
                break;
            end

            % Check max range
            if horizontal_range > max_range
                break;
            end

            current_alt = next_alt;
        end

        if crossed_receiver && horizontal_range <= max_range
            landing_ranges(r) = horizontal_range;
        end
    end

end


function idx = find_nearest_idx(grid, value)
% FIND_NEAREST_IDX Finds index of nearest value in a sorted grid.
    [~, idx] = min(abs(grid - value));
end


function merged = merge_adjacent_zones(zones)
% MERGE_ADJACENT_ZONES Merges overlapping or adjacent zones at the same azimuth.

    if isempty(zones)
        merged = zones;
        return;
    end

    merged = zones(1);

    for i = 2:length(zones)
        combined = false;
        for j = 1:length(merged)
            % Check if same azimuth band and overlapping/adjacent range
            if zones(i).azimuth_start_deg == merged(j).azimuth_start_deg && ...
               zones(i).azimuth_end_deg == merged(j).azimuth_end_deg && ...
               zones(i).range_start_km <= merged(j).range_end_km * 1.1
                % Merge: extend range
                merged(j).range_start_km = min(merged(j).range_start_km, ...
                    zones(i).range_start_km);
                merged(j).range_end_km = max(merged(j).range_end_km, ...
                    zones(i).range_end_km);
                combined = true;
                break;
            end
        end
        if ~combined
            merged(end + 1) = zones(i); %#ok<AGROW>
        end
    end

end
