function waveform = generate_supersonic(source_config)
% GENERATE_SUPERSONIC Generates an N-wave pressure signature for a supersonic vehicle
% using Whitham's F-Function.
%
% The N-wave is the characteristic dual-impulse signature of a sonic boom:
%   - Sharp positive overpressure (leading shock)
%   - Linear decay through zero to negative underpressure
%   - Sharp return to ambient (trailing shock)
%
% The N-wave duration scales inversely with Mach number:
%   T_N = 0.1 / sqrt(M^2 - 1)
%
% Peak overpressure is computed from Whitham theory:
%   delta_P = 0.53 * P0 * (M^2 - 1)^(1/8) * A_e^(3/4) / r^(3/4)
%
% Input:
%   source_config (struct):
%     .type              - string: must be 'supersonic'
%     .params            - struct with:
%       .mach            - scalar > 1.0: vehicle Mach number
%       .cross_section_area - scalar > 0: equivalent cross-sectional area (m^2)
%     .sample_rate       - scalar Hz (default 100, range 10-1000)
%     .duration          - scalar seconds (total waveform duration)
%
% Output:
%   waveform (struct):
%     .pressure    - [1 x N] double, Pascals (N-wave signature)
%     .time        - [1 x N] double, seconds
%     .sample_rate - scalar Hz
%     .source_type - 'supersonic'
%     .params      - struct (copy of input params for traceability)
%     .metadata    - struct with generation info
%
% Model: Whitham's F-Function (supersonic vehicle sonic boom)
% Reference: Whitham, G.B. (1952), "The flow pattern of a supersonic projectile"
%
% All units SI: Pascals, meters, seconds.

    %% Validate inputs
    if ~isstruct(source_config)
        error('generate_supersonic:invalidInput', 'source_config must be a struct.');
    end

    % Validate required fields
    if ~isfield(source_config, 'params') || ~isstruct(source_config.params)
        error('generate_supersonic:missingParams', 'source_config.params must be a struct.');
    end

    params = source_config.params;

    if ~isfield(params, 'mach') || ~isnumeric(params.mach) || ~isscalar(params.mach)
        error('generate_supersonic:invalidMach', 'params.mach must be a numeric scalar.');
    end
    if params.mach <= 1.0
        error('generate_supersonic:invalidMach', ...
            'params.mach must be > 1.0 for supersonic source. Got %.4f.', params.mach);
    end

    if ~isfield(params, 'cross_section_area') || ~isnumeric(params.cross_section_area) || ~isscalar(params.cross_section_area)
        error('generate_supersonic:invalidArea', 'params.cross_section_area must be a numeric scalar.');
    end
    if params.cross_section_area <= 0
        error('generate_supersonic:invalidArea', ...
            'params.cross_section_area must be > 0. Got %.4f.', params.cross_section_area);
    end

    % Extract sample rate (default 100 Hz)
    if isfield(source_config, 'sample_rate') && ~isempty(source_config.sample_rate)
        fs = source_config.sample_rate;
    else
        fs = 100;
    end

    if fs < 10 || fs > 1000
        error('generate_supersonic:invalidSampleRate', ...
            'sample_rate must be in [10, 1000] Hz. Got %.2f.', fs);
    end

    % Extract duration
    if ~isfield(source_config, 'duration') || ~isnumeric(source_config.duration) || source_config.duration <= 0
        error('generate_supersonic:invalidDuration', ...
            'source_config.duration must be a positive numeric scalar.');
    end
    total_duration = source_config.duration;

    %% Extract physical parameters
    M = params.mach;                    % Mach number (dimensionless)
    A_e = params.cross_section_area;    % Equivalent cross-sectional area (m^2)

    %% Compute N-wave characteristics using Whitham theory

    % Reference conditions
    P0 = 101325;            % Standard atmospheric pressure (Pa)
    r_ref = 1000;           % Reference distance: 1 km = 1000 m

    % Peak overpressure (Whitham theory)
    % delta_P = 0.53 * P0 * (M^2 - 1)^(1/8) * A_e^(3/4) / r^(3/4)
    beta = sqrt(M^2 - 1);  % Prandtl-Glauert factor
    delta_P = 0.53 * P0 * (M^2 - 1)^(1/8) * A_e^(3/4) / r_ref^(3/4);

    % N-wave duration scales inversely with Mach number
    % T_N = 0.1 / sqrt(M^2 - 1)
    T_N = 0.1 / beta;

    %% Generate time vector
    dt = 1 / fs;
    t = 0:dt:(total_duration - dt);
    N_samples = length(t);

    %% Construct N-wave waveform
    % The N-wave shape:
    %   1. Linear rise from 0 to +delta_P at t=0 (leading shock - instantaneous in ideal case)
    %   2. Linear decrease from +delta_P to -delta_P over duration T_N
    %   3. Linear rise from -delta_P to 0 (trailing shock - instantaneous in ideal case)
    %   4. Remainder of signal = 0 (ambient)
    %
    % For discrete sampling, the leading/trailing shocks are captured within one sample.

    pressure = zeros(1, N_samples);

    % Find samples within the N-wave duration
    % N-wave starts at t=0 and lasts for T_N seconds
    n_wave_samples = round(T_N * fs);

    if n_wave_samples < 2
        % If T_N is too short for even 2 samples, create a minimal 2-sample N-wave
        n_wave_samples = 2;
    end

    % Ensure N-wave fits within total waveform
    n_wave_samples = min(n_wave_samples, N_samples);

    % Linear decrease from +delta_P to -delta_P over T_N
    % At t=0: pressure = +delta_P (leading shock)
    % At t=T_N: pressure = -delta_P (just before trailing shock)
    if n_wave_samples >= 1
        pressure(1:n_wave_samples) = linspace(delta_P, -delta_P, n_wave_samples);
    end

    % Remainder is zero (ambient pressure - already initialized)

    %% Build output waveform struct
    waveform.pressure = pressure;
    waveform.time = t;
    waveform.sample_rate = fs;
    waveform.source_type = 'supersonic';
    waveform.params = params;
    waveform.metadata = struct( ...
        'model', 'Whitham F-Function', ...
        'model_version', 'Whitham-FFunction-v1.0', ...
        'generation_time', datestr(now, 'yyyy-mm-dd HH:MM:SS'), ...
        'peak_overpressure_Pa', delta_P, ...
        'n_wave_duration_s', T_N, ...
        'reference_range_m', r_ref, ...
        'mach_number', M, ...
        'cross_section_area_m2', A_e, ...
        'units', 'SI (Pa, s, Hz)' ...
    );

end
