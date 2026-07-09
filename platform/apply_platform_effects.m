function platform_output = apply_platform_effects(incident_signal, platform_config, atm_profile)
% APPLY_PLATFORM_EFFECTS Adds platform noise and enforces SWaP-C constraints.
%
% Top-level platform dispatcher that validates SWaP-C constraints, generates
% composite platform noise, adds it to the incident acoustic signal, and
% computes the platform drift trajectory.
%
% Input:
%   incident_signal  - struct with .pressure [1xN] and .time [1xN] and .sample_rate
%   platform_config  - struct:
%     .type            - 'zero_pressure'|'super_pressure'
%     .altitude_km     - scalar (15-30)
%     .position        - [x, y] in km
%     .pendulum_freq   - scalar Hz (0.20-0.25)
%     .pendulum_amp    - scalar Pa (default 0.003)
%     .wind_noise_rms  - scalar Pa (default 0.005)
%     .spin_freq       - scalar Hz (0.01-0.1)
%     .spin_amp        - scalar Pa (default <= 0.002)
%     .payload_mass_kg - scalar (max 2.4)
%     .power_nominal_W - scalar (max 4.5)
%     .power_peak_W    - scalar (max 18)
%     .station_keep_radius_km - scalar (super_pressure only)
%   atm_profile   - struct (Atmospheric_Profile)
%
% Output:
%   platform_output (struct):
%     .pressure_with_noise - [1 x N] double, Pascals
%     .platform_noise      - [1 x N] double, Pascals (composite)
%     .time                - [1 x N] double, seconds
%     .position_history    - [M x 2] double, km (drift trajectory)
%
% Requirements: 4.3, 4.4, 4.9

    %% 1. Validate SWaP-C constraints (Requirements 4.4, 4.9)
    % Max payload mass: 2.4 kg
    if isfield(platform_config, 'payload_mass_kg')
        if platform_config.payload_mass_kg > 2.4
            error('apply_platform_effects:constraintViolation', ...
                'SWaP-C violation: payload_mass_kg (%.4f kg) exceeds maximum of 2.4 kg.', ...
                platform_config.payload_mass_kg);
        end
    end

    % Max nominal power: 4.5 W
    if isfield(platform_config, 'power_nominal_W')
        if platform_config.power_nominal_W > 4.5
            error('apply_platform_effects:constraintViolation', ...
                'SWaP-C violation: power_nominal_W (%.4f W) exceeds maximum of 4.5 W.', ...
                platform_config.power_nominal_W);
        end
    end

    % Max peak power: 18 W
    if isfield(platform_config, 'power_peak_W')
        if platform_config.power_peak_W > 18
            error('apply_platform_effects:constraintViolation', ...
                'SWaP-C violation: power_peak_W (%.4f W) exceeds maximum of 18 W.', ...
                platform_config.power_peak_W);
        end
    end

    %% 2. Determine signal parameters
    sample_rate = incident_signal.sample_rate;
    N = length(incident_signal.pressure);
    duration = incident_signal.time(end) - incident_signal.time(1) + (1 / sample_rate);

    %% 3. Generate platform noise (Requirements 4.1, 4.2, 4.7, 4.8)
    noise_output = generate_platform_noise(platform_config, duration, sample_rate);

    % Ensure noise length matches incident signal length
    composite_noise = noise_output.composite;
    if length(composite_noise) > N
        composite_noise = composite_noise(1:N);
    elseif length(composite_noise) < N
        composite_noise = [composite_noise, zeros(1, N - length(composite_noise))];
    end

    %% 4. Add composite platform noise to incident signal (Requirement 4.7)
    pressure_with_noise = incident_signal.pressure + composite_noise;

    %% 5. Compute platform trajectory (Requirements 4.5, 4.6)
    trajectory = compute_platform_trajectory(platform_config, atm_profile, duration);

    %% 6. Assemble output struct
    platform_output.pressure_with_noise = pressure_with_noise;
    platform_output.platform_noise = composite_noise;
    platform_output.time = incident_signal.time;
    platform_output.position_history = trajectory.position_history;

end
