function waveform = generate_explosion(source_config)
% GENERATE_EXPLOSION Generates explosion source waveform using the Friedlander Equation
% with Kinney-Graham empirical parameters and Sachs Scaling for altitude adjustment.
%
% Physics Model: Friedlander Equation
%   P(t) = Ps * (1 - t/t_pos) * exp(-b * t/t_pos)  for 0 <= t <= t_pos
%   Negative phase modeled as inverted decaying lobe for t > t_pos
%
% Scaling: Kinney-Graham empirical relations for peak overpressure and positive
%   phase duration as functions of scaled distance Z = R / W^(1/3).
%   Sachs Scaling adjusts for ambient pressure at altitude.
%
% Input:
%   source_config (struct):
%     .type         - string: must be 'explosion'
%     .params       - struct with fields:
%       .yield_kg          - scalar > 0: TNT-equivalent yield in kg
%       .altitude_m        - (optional) scalar: source altitude in meters (default 0)
%       .range_m           - (optional) scalar > 0: reference range in meters (default 1000)
%       .decay_constant    - (optional) scalar: Friedlander decay param b (default 4.0)
%     .sample_rate  - (optional) scalar Hz (default 100, range 10-1000)
%     .duration     - (optional) scalar seconds (default: auto-computed from t_pos)
%
% Output:
%   waveform (struct):
%     .pressure    - [1 x N] double, Pascals
%     .time        - [1 x N] double, seconds
%     .sample_rate - scalar Hz
%     .source_type - 'explosion'
%     .params      - struct (copy of input params for traceability)
%     .metadata    - struct with .generation_time, .model_version
%
% References:
%   - Kinney & Graham, "Explosive Shocks in Air" (1985)
%   - Friedlander, "The Diffraction of Sound Pulses" (1946)
%   - Sachs, "The Dependence of Blast on Ambient Pressure and Temperature" (1944)
%
% See also: generate_source, validate_source_config

    %% Input validation
    if ~isstruct(source_config)
        error('generate_explosion:invalidInput', 'source_config must be a struct.');
    end

    if ~isfield(source_config, 'params') || ~isstruct(source_config.params)
        error('generate_explosion:missingParams', 'source_config.params must be a struct.');
    end

    params = source_config.params;

    if ~isfield(params, 'yield_kg')
        error('generate_explosion:missingYield', 'params.yield_kg is required.');
    end

    if ~isnumeric(params.yield_kg) || ~isscalar(params.yield_kg) || params.yield_kg <= 0
        error('generate_explosion:invalidYield', ...
            'params.yield_kg must be a positive scalar. Got: %g', params.yield_kg);
    end

    %% Extract parameters with defaults
    W = params.yield_kg;  % TNT-equivalent yield in kg

    % Source altitude (meters) - affects ambient pressure via Sachs Scaling
    if isfield(params, 'altitude_m')
        altitude_m = params.altitude_m;
    else
        altitude_m = 0;
    end

    % Reference range from source (meters)
    if isfield(params, 'range_m')
        R = params.range_m;
    else
        R = 1000;  % Default 1 km
    end

    if R <= 0
        error('generate_explosion:invalidRange', ...
            'params.range_m must be > 0. Got: %g', R);
    end

    % Friedlander decay constant
    if isfield(params, 'decay_constant')
        b = params.decay_constant;
    else
        b = 4.0;  % Typical far-field value (range 1.5-6)
    end

    % Sample rate
    if isfield(source_config, 'sample_rate') && ~isempty(source_config.sample_rate)
        fs = source_config.sample_rate;
    else
        fs = 100;  % Default 100 Hz
    end

    if fs < 10 || fs > 1000
        error('generate_explosion:invalidSampleRate', ...
            'sample_rate must be in [10, 1000] Hz. Got %.2f.', fs);
    end

    %% Sachs Scaling: Compute ambient pressure at altitude
    % Use standard atmosphere barometric formula
    % P = P0 * (1 - L*h/T0)^(g*M/(R_gas*L))
    P0_sea = 101325;  % Pa, standard sea-level pressure
    T0 = 288.15;      % K, standard sea-level temperature
    L = 0.0065;       % K/m, temperature lapse rate (troposphere)
    g = 9.80665;      % m/s^2
    M_air = 0.0289644; % kg/mol, molar mass of air
    R_gas = 8.31447;  % J/(mol*K), universal gas constant

    if altitude_m <= 11000
        % Troposphere
        P_ambient = P0_sea * (1 - L * altitude_m / T0)^(g * M_air / (R_gas * L));
    elseif altitude_m <= 20000
        % Lower stratosphere (isothermal layer)
        P_11km = P0_sea * (1 - L * 11000 / T0)^(g * M_air / (R_gas * L));
        T_11km = T0 - L * 11000;  % ~216.65 K
        P_ambient = P_11km * exp(-g * M_air * (altitude_m - 11000) / (R_gas * T_11km));
    elseif altitude_m <= 32000
        % Upper stratosphere (lapse rate +0.001 K/m)
        P_11km = P0_sea * (1 - L * 11000 / T0)^(g * M_air / (R_gas * L));
        T_11km = T0 - L * 11000;
        P_20km = P_11km * exp(-g * M_air * 9000 / (R_gas * T_11km));
        T_20km = T_11km;  % Isothermal to 20 km
        L2 = -0.001;  % K/m (temperature increases above 20 km)
        P_ambient = P_20km * ((T_20km + L2 * (altitude_m - 20000)) / T_20km)^(g * M_air / (R_gas * L2));
    else
        % Above 32 km - extended approximation
        P_11km = P0_sea * (1 - L * 11000 / T0)^(g * M_air / (R_gas * L));
        T_11km = T0 - L * 11000;
        P_20km = P_11km * exp(-g * M_air * 9000 / (R_gas * T_11km));
        T_20km = T_11km;
        L2 = -0.001;
        P_32km = P_20km * ((T_20km + L2 * 12000) / T_20km)^(g * M_air / (R_gas * L2));
        T_32km = T_20km + L2 * 12000;
        L3 = -0.0028;  % K/m
        P_ambient = P_32km * ((T_32km + L3 * (altitude_m - 32000)) / T_32km)^(g * M_air / (R_gas * L3));
    end

    % Sachs scaling: pressure ratio adjusts the effective yield
    % The scaling adjusts overpressure: Ps_altitude = Ps_sealevel * (P_ambient / P0_sea)
    pressure_ratio = P_ambient / P0_sea;

    %% Kinney-Graham Empirical Relations
    % Scaled distance: Z = R / W^(1/3) in m/kg^(1/3)
    Z = R / (W^(1/3));

    % Peak overpressure ratio (Kinney-Graham relation):
    % Ps/P0 = 808 * (1 + (Z/4.5)^2) /
    %         (sqrt(1 + (Z/0.048)^2) * sqrt(1 + (Z/0.32)^2) * sqrt(1 + (Z/1.35)^2))
    Ps_ratio = 808 * (1 + (Z / 4.5)^2) / ...
        (sqrt(1 + (Z / 0.048)^2) * sqrt(1 + (Z / 0.32)^2) * sqrt(1 + (Z / 1.35)^2));

    % Apply Sachs Scaling: adjust overpressure for ambient pressure
    Ps = Ps_ratio * P_ambient;

    % Positive phase duration (empirical fit from Kinney-Graham):
    % t+/W^(1/3) = 980 * (1 + (Z/0.54)^10) /
    %              ((1 + (Z/0.02)^3) * (1 + (Z/0.74)^6) * sqrt(1 + (Z/6.9)^2))
    % Result in ms/kg^(1/3), convert to seconds
    t_pos_scaled = 980 * (1 + (Z / 0.54)^10) / ...
        ((1 + (Z / 0.02)^3) * (1 + (Z / 0.74)^6) * sqrt(1 + (Z / 6.9)^2));

    % Convert from ms/kg^(1/3) to seconds
    t_pos = (t_pos_scaled / 1000) * W^(1/3);

    % Sachs scaling also affects duration: t_adjusted = t * (P0/P_ambient)^(1/3)
    % This accounts for lower sound speed and different blast evolution at altitude
    t_pos = t_pos * (P0_sea / P_ambient)^(1/3);

    %% Duration
    % Negative phase duration is approximately 1.5-2x the positive phase
    t_neg = 1.5 * t_pos;

    if isfield(source_config, 'duration') && ~isempty(source_config.duration)
        duration = source_config.duration;
    else
        % Auto-compute: include positive phase + negative phase + some settling
        duration = t_pos + t_neg + 0.5 * t_pos;
    end

    %% Generate time vector
    dt = 1 / fs;
    time = 0:dt:(duration - dt);
    N = length(time);

    %% Compute Friedlander waveform
    pressure = zeros(1, N);

    for i = 1:N
        t = time(i);

        if t <= t_pos
            % Positive phase: Friedlander equation
            % P(t) = Ps * (1 - t/t_pos) * exp(-b * t/t_pos)
            tau = t / t_pos;
            pressure(i) = Ps * (1 - tau) * exp(-b * tau);

        elseif t <= (t_pos + t_neg)
            % Negative phase: undershoot modeled as inverted decaying pulse
            % P(t) = -Ps_neg * sin(pi * (t - t_pos) / t_neg) * exp(-alpha * (t - t_pos))
            t_shifted = t - t_pos;
            tau_neg = t_shifted / t_neg;

            % Negative phase peak amplitude is typically 0.2-0.4 of positive peak
            Ps_neg = 0.3 * Ps;

            % Decay rate for negative phase
            alpha_neg = 2.0 / t_neg;

            pressure(i) = -Ps_neg * sin(pi * tau_neg) * exp(-alpha_neg * t_shifted);
        else
            % Post-blast: signal has decayed to zero
            pressure(i) = 0;
        end
    end

    %% Build output waveform struct
    waveform.pressure = pressure;
    waveform.time = time;
    waveform.sample_rate = fs;
    waveform.source_type = 'explosion';
    waveform.params = params;
    waveform.metadata.generation_time = datestr(now, 'yyyy-mm-dd HH:MM:SS');
    waveform.metadata.model_version = 'Friedlander-KinneyGraham-v1.0';
    waveform.metadata.peak_overpressure_Pa = Ps;
    waveform.metadata.positive_phase_duration_s = t_pos;
    waveform.metadata.negative_phase_duration_s = t_neg;
    waveform.metadata.scaled_distance_m_kg13 = Z;
    waveform.metadata.ambient_pressure_Pa = P_ambient;
    waveform.metadata.pressure_ratio = pressure_ratio;
    waveform.metadata.decay_constant = b;

end
