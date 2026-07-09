function trajectory = compute_platform_trajectory(platform_config, atm_profile, duration, time_step)
% COMPUTE_PLATFORM_TRAJECTORY Computes platform position over time based on
% platform type and atmospheric wind fields.
%
% For zero-pressure balloons: models passive drift from ambient wind at the
% platform altitude. The balloon moves with the wind (no station-keeping).
%
% For super-pressure balloons: models station-keeping within a configurable
% radius from the initial center point. Wind pushes the platform but it
% corrects back to within the station_keep_radius_km boundary.
%
% Input:
%   platform_config - struct:
%     .type             - 'zero_pressure' or 'super_pressure'
%     .position         - [x, y] initial position in km
%     .altitude_km      - scalar (15-30)
%     .station_keep_radius_km - scalar (super_pressure only)
%   atm_profile   - struct with .altitude_km, .wind_speed_ms, .wind_dir_deg
%   duration      - scalar seconds
%   time_step     - scalar seconds (default 60)
%
% Output:
%   trajectory (struct):
%     .position_history - [M x 2] double, km (x, y positions at each time step)
%     .time             - [M x 1] double, seconds
%     .drift_speed_ms   - mean drift speed (m/s)
%     .max_displacement_km - maximum displacement from initial position
%     .platform_type    - string
%
% Physics:
%   Zero-pressure: v_x = wind_speed * sin(wind_dir_rad)
%                  v_y = wind_speed * cos(wind_dir_rad)
%                  pos(t+dt) = pos(t) + v * dt / 1000  (m to km conversion)
%
%   Super-pressure: drift with clamping to station_keep_radius_km boundary.
%                   Adds bounded random walk for realism.
%
% Requirements: 4.5, 4.6

    %% Default time step
    if nargin < 4 || isempty(time_step)
        time_step = 60;  % seconds
    end

    %% Input validation
    if ~isstruct(platform_config)
        error('compute_platform_trajectory:invalidInput', ...
            'platform_config must be a struct.');
    end
    if ~isfield(platform_config, 'type') || ...
       ~isfield(platform_config, 'position') || ...
       ~isfield(platform_config, 'altitude_km')
        error('compute_platform_trajectory:missingField', ...
            'platform_config must contain fields: type, position, altitude_km.');
    end
    if ~ismember(char(platform_config.type), {'zero_pressure', 'super_pressure'})
        error('compute_platform_trajectory:invalidType', ...
            'platform_config.type must be "zero_pressure" or "super_pressure". Got "%s".', ...
            char(platform_config.type));
    end
    if platform_config.altitude_km < 15 || platform_config.altitude_km > 30
        error('compute_platform_trajectory:invalidAltitude', ...
            'platform_config.altitude_km must be in [15, 30]. Got %.2f.', ...
            platform_config.altitude_km);
    end
    if strcmp(char(platform_config.type), 'super_pressure')
        if ~isfield(platform_config, 'station_keep_radius_km')
            error('compute_platform_trajectory:missingField', ...
                'Super-pressure platform requires station_keep_radius_km field.');
        end
        if platform_config.station_keep_radius_km <= 0
            error('compute_platform_trajectory:invalidRadius', ...
                'station_keep_radius_km must be positive. Got %.4f.', ...
                platform_config.station_keep_radius_km);
        end
    end
    if duration <= 0
        error('compute_platform_trajectory:invalidDuration', ...
            'duration must be positive. Got %.2f.', duration);
    end
    if time_step <= 0
        error('compute_platform_trajectory:invalidTimeStep', ...
            'time_step must be positive. Got %.2f.', time_step);
    end

    %% Interpolate wind at platform altitude
    wind_speed = interp1(atm_profile.altitude_km, atm_profile.wind_speed_ms, ...
        platform_config.altitude_km, 'linear', 'extrap');
    wind_dir_deg = interp1(atm_profile.altitude_km, atm_profile.wind_dir_deg, ...
        platform_config.altitude_km, 'linear', 'extrap');

    % Convert wind direction to radians
    wind_dir_rad = deg2rad(wind_dir_deg);

    % Compute wind velocity components (m/s)
    % Convention: wind_dir is the direction wind is blowing FROM (meteorological)
    % v_x = wind_speed * sin(wind_dir_rad), v_y = wind_speed * cos(wind_dir_rad)
    v_x = wind_speed * sin(wind_dir_rad);  % m/s
    v_y = wind_speed * cos(wind_dir_rad);  % m/s

    %% Time vector
    time_vec = (0:time_step:duration)';
    M = length(time_vec);

    %% Initialize position history
    position_history = zeros(M, 2);
    position_history(1, :) = platform_config.position(:)';
    initial_pos = platform_config.position(:)';

    %% Compute trajectory based on platform type
    if strcmp(char(platform_config.type), 'zero_pressure')
        % Zero-pressure: passive drift with the wind
        % Position updated each time step: pos(t+dt) = pos(t) + v * dt / 1000
        for k = 2:M
            position_history(k, 1) = position_history(k-1, 1) + v_x * time_step / 1000;
            position_history(k, 2) = position_history(k-1, 2) + v_y * time_step / 1000;
        end

    elseif strcmp(char(platform_config.type), 'super_pressure')
        % Super-pressure: drift with station-keeping clamping
        % When displacement from center exceeds radius, correct back to boundary
        % Add slow random walk bounded within the radius for realism
        radius = platform_config.station_keep_radius_km;

        % Random walk scale: small perturbations representing micro-adjustments
        % Scale random walk to be small relative to station-keeping radius
        random_walk_scale = radius * 0.01;  % 1% of radius per step

        for k = 2:M
            % Apply wind drift
            new_x = position_history(k-1, 1) + v_x * time_step / 1000;
            new_y = position_history(k-1, 2) + v_y * time_step / 1000;

            % Add small random walk for realism
            new_x = new_x + random_walk_scale * randn(1);
            new_y = new_y + random_walk_scale * randn(1);

            % Compute displacement from initial (center) position
            dx = new_x - initial_pos(1);
            dy = new_y - initial_pos(2);
            displacement = sqrt(dx^2 + dy^2);

            % Station-keeping: clamp to radius boundary if exceeded
            if displacement > radius
                % Steer back to boundary: scale displacement vector to radius
                scale_factor = radius / displacement;
                new_x = initial_pos(1) + dx * scale_factor;
                new_y = initial_pos(2) + dy * scale_factor;
            end

            position_history(k, :) = [new_x, new_y];
        end
    end

    %% Compute output metrics
    % Displacement from initial position at each time step
    displacements = sqrt((position_history(:,1) - initial_pos(1)).^2 + ...
                         (position_history(:,2) - initial_pos(2)).^2);

    % Mean drift speed in m/s
    % Total distance traveled (sum of step-to-step distances) / total time
    step_distances_km = sqrt(diff(position_history(:,1)).^2 + ...
                             diff(position_history(:,2)).^2);
    total_distance_km = sum(step_distances_km);
    total_time_s = time_vec(end);
    if total_time_s > 0
        drift_speed_ms = (total_distance_km * 1000) / total_time_s;  % km to m
    else
        drift_speed_ms = 0;
    end

    %% Assemble output struct
    trajectory.position_history = position_history;
    trajectory.time = time_vec;
    trajectory.drift_speed_ms = drift_speed_ms;
    trajectory.max_displacement_km = max(displacements);
    trajectory.platform_type = char(platform_config.type);

end
