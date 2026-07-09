function tof = compute_time_of_flight(source_pos, receiver_pos, atm_profile)
% COMPUTE_TIME_OF_FLIGHT Computes acoustic travel time via numerical integration
%
% Computes the time of flight for an acoustic signal propagating from source
% to receiver by numerically integrating the inverse of the effective sound
% speed profile along the propagation path using trapezoidal integration.
%
% Input:
%   source_pos    - [x, y, alt] in km (alt is altitude in km)
%   receiver_pos  - [x, y, alt] in km (alt is altitude in km)
%   atm_profile   - struct with:
%     .altitude_km    - [1 x A] altitude grid (km)
%     .temperature_K  - [1 x A] temperature (K) at each altitude
%     .wind_speed_ms  - [1 x A] effective wind speed (m/s) at each altitude
%     .wind_dir_deg   - [1 x A] wind direction (degrees) at each altitude
%
% Output:
%   tof (struct):
%     .time_seconds      - scalar, time of flight (resolution 0.1 s or finer)
%     .effective_speed_ms - mean effective sound speed along path (m/s)
%     .path_length_km    - total path length (km)
%
% Physics:
%   Effective sound speed: c_eff(z) = sqrt(gamma*R*T(z)/M_air) + wind_along_path
%   Time of flight: integral of ds / c_eff along the propagation path
%   Uses trapezoidal numerical integration through atmospheric layers
%   Resolution must be 0.1 seconds or finer
%
% Requirements: 2.6

    %% Input validation
    if nargin < 3
        error('compute_time_of_flight:invalidInput', ...
            'source_pos, receiver_pos, and atm_profile are required.');
    end
    if length(source_pos) ~= 3
        error('compute_time_of_flight:invalidInput', ...
            'source_pos must be [x, y, alt] in km.');
    end
    if length(receiver_pos) ~= 3
        error('compute_time_of_flight:invalidInput', ...
            'receiver_pos must be [x, y, alt] in km.');
    end

    %% Physical constants
    gamma = 1.4;        % Ratio of specific heats for dry air
    R = 8.314;          % Universal gas constant (J/(mol*K))
    M_air = 0.0289644;  % Molar mass of dry air (kg/mol)

    %% Compute path geometry
    dx = receiver_pos(1) - source_pos(1);  % km
    dy = receiver_pos(2) - source_pos(2);  % km
    dz = receiver_pos(3) - source_pos(3);  % km (altitude difference)

    % Total slant range (3D Euclidean distance)
    path_length_km = sqrt(dx^2 + dy^2 + dz^2);

    % Handle zero-distance case
    if path_length_km < 1e-10
        tof.time_seconds = 0.0;
        tof.effective_speed_ms = 0.0;
        tof.path_length_km = 0.0;
        return;
    end

    %% Compute propagation direction for wind projection
    % Azimuth angle of propagation direction (degrees from north, clockwise)
    propagation_azimuth_deg = atan2d(dx, dy);  % atan2(east, north) gives bearing
    if propagation_azimuth_deg < 0
        propagation_azimuth_deg = propagation_azimuth_deg + 360;
    end

    %% Set up path integration with fine altitude sampling
    % Create fine altitude grid along the propagation path
    alt_source = source_pos(3);
    alt_receiver = receiver_pos(3);

    % Determine integration step - use fine steps to achieve 0.1 s resolution
    % Use at most 0.1 km steps (100 m) for good numerical accuracy
    min_alt = min(alt_source, alt_receiver);
    max_alt = max(alt_source, alt_receiver);
    alt_range = max_alt - min_alt;

    if alt_range < 0.001
        % Nearly horizontal path - use uniform sampling along horizontal distance
        % Number of integration points (at least 100 for accuracy)
        N_points = max(100, ceil(path_length_km / 0.1));
        s = linspace(0, path_length_km, N_points);  % Distance along path (km)

        % Altitude at each point along path (linear interpolation between endpoints)
        z_path = alt_source + (alt_receiver - alt_source) * s / path_length_km;
    else
        % Path with significant altitude change
        % Create altitude grid with 0.1 km steps (or finer if short path)
        step_size = min(0.1, alt_range / 100);
        if alt_source <= alt_receiver
            z_path = alt_source:step_size:alt_receiver;
            if z_path(end) ~= alt_receiver
                z_path = [z_path, alt_receiver];
            end
        else
            z_path = alt_source:-step_size:alt_receiver;
            if z_path(end) ~= alt_receiver
                z_path = [z_path, alt_receiver];
            end
        end

        % Compute distance along path for each altitude step
        % For a straight-line path, distance along path is proportional to progress
        fraction = (z_path - alt_source) / (alt_receiver - alt_source);
        s = fraction * path_length_km;
    end

    %% Compute effective sound speed at each point along path
    % Interpolate temperature and wind at each path altitude
    T_path = interp1(atm_profile.altitude_km, atm_profile.temperature_K, ...
        z_path, 'linear', 'extrap');
    wind_speed_path = interp1(atm_profile.altitude_km, atm_profile.wind_speed_ms, ...
        z_path, 'linear', 'extrap');
    wind_dir_path = interp1(atm_profile.altitude_km, atm_profile.wind_dir_deg, ...
        z_path, 'linear', 'extrap');

    % Adiabatic sound speed: c(z) = sqrt(gamma * R * T(z) / M_air)
    c_adiabatic = sqrt(gamma * R * T_path / M_air);  % m/s

    % Wind component along propagation direction
    % Wind direction is the direction FROM which the wind blows (meteorological convention)
    % or the direction the wind is blowing TO (varies by data source).
    % Using standard: wind_dir is direction wind is coming FROM
    % Component along propagation path:
    %   wind_along = wind_speed * cos(wind_dir - propagation_dir)
    % But we want the component that adds to sound speed in propagation direction:
    %   c_eff = c_adiabatic + wind_speed * cos(angle between wind_TO_dir and propagation_dir)
    % wind blowing FROM wind_dir means it blows TO (wind_dir + 180)
    wind_to_dir = wind_dir_path + 180;
    angle_diff_deg = wind_to_dir - propagation_azimuth_deg;
    wind_along_path = wind_speed_path .* cosd(angle_diff_deg);

    % Effective sound speed along the propagation path (m/s)
    c_eff = c_adiabatic + wind_along_path;

    % Ensure effective sound speed is physically reasonable (> 0)
    c_eff = max(c_eff, 100);  % Minimum 100 m/s to prevent division by zero

    %% Numerical integration using trapezoidal rule
    % Time of flight = integral of ds / c_eff(s)
    % Convert path distance increments from km to meters
    ds_m = diff(s) * 1000;  % Convert km to meters

    % Inverse of effective sound speed at midpoints (trapezoidal rule)
    % Use average of consecutive points
    c_eff_avg = (c_eff(1:end-1) + c_eff(2:end)) / 2;

    % dt for each segment
    dt_segments = ds_m ./ c_eff_avg;  % seconds

    % Total time of flight
    time_seconds = sum(dt_segments);

    %% Compute mean effective sound speed
    path_length_m = path_length_km * 1000;  % Convert to meters
    effective_speed_ms = path_length_m / time_seconds;

    %% Round to 0.1 second resolution (but store full precision internally)
    % The requirement states resolution of 0.1 seconds or finer.
    % We store the full-precision value (which is finer than 0.1 s).

    %% Assemble output struct
    tof.time_seconds = time_seconds;
    tof.effective_speed_ms = effective_speed_ms;
    tof.path_length_km = path_length_km;

end
