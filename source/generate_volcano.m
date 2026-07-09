function waveform = generate_volcano(source_config)
% GENERATE_VOLCANO Generates volcanic eruption infrasound waveform using either
% Helmholtz Resonator model (for tremor) or Acoustic Monopole-Dipole model
% (for explosive events).
%
% Physics Models:
%   1. Helmholtz Resonator (tremor mode):
%      Resonant frequency: f = (c / (2*pi)) * sqrt(A / (V * L))
%      where A = pi*(D/2)^2 (vent cross-section area),
%            V = (4/3)*pi*D^3 (cavity volume estimate),
%            L = D (effective neck length),
%            c = 400 m/s (speed of sound in volcanic gas)
%      Produces quasi-periodic oscillation at the resonant frequency with
%      amplitude modulation and slight randomness for realism.
%
%   2. Acoustic Monopole-Dipole (explosive mode):
%      Monopole pressure: P_monopole = rho * Q_dot / (4*pi*r)
%      where Q_dot = eruption_rate (volumetric flow rate in m^3/s)
%      Dipole adds directional asymmetry (smaller amplitude).
%      Produces impulsive waveforms using Gaussian pulse envelope with
%      low-frequency content.
%      Reference distance r = 1000 m.
%
% Input:
%   source_config (struct):
%     .type         - string: must be 'volcano'
%     .params       - struct with fields:
%       .vent_diameter  - scalar > 0: vent diameter in meters
%       .eruption_rate  - scalar > 0: volumetric eruption rate in m^3/s
%       .eruption_type  - string: 'tremor' or 'explosive'
%     .sample_rate  - (optional) scalar Hz (default 100, range 10-1000)
%     .duration     - scalar > 0: waveform duration in seconds
%
% Output:
%   waveform (struct):
%     .pressure    - [1 x N] double, Pascals
%     .time        - [1 x N] double, seconds
%     .sample_rate - scalar Hz
%     .source_type - 'volcano'
%     .params      - struct (copy of input params for traceability)
%     .metadata    - struct with generation info
%
% References:
%   - Fee & Matoza, "An overview of volcano infrasound" (2013)
%   - Johnson & Ripepe, "Volcano infrasound: A review" (2011)
%
% See also: generate_source, generate_explosion, generate_supersonic

    %% Input validation
    if ~isstruct(source_config)
        error('generate_volcano:invalidInput', 'source_config must be a struct.');
    end

    if ~isfield(source_config, 'params') || ~isstruct(source_config.params)
        error('generate_volcano:missingParams', 'source_config.params must be a struct.');
    end

    params = source_config.params;

    % Validate vent_diameter
    if ~isfield(params, 'vent_diameter')
        error('generate_volcano:missingVentDiameter', 'params.vent_diameter is required.');
    end
    if ~isnumeric(params.vent_diameter) || ~isscalar(params.vent_diameter) || params.vent_diameter <= 0
        error('generate_volcano:invalidVentDiameter', ...
            'params.vent_diameter must be a positive scalar. Got: %g', params.vent_diameter);
    end

    % Validate eruption_rate
    if ~isfield(params, 'eruption_rate')
        error('generate_volcano:missingEruptionRate', 'params.eruption_rate is required.');
    end
    if ~isnumeric(params.eruption_rate) || ~isscalar(params.eruption_rate) || params.eruption_rate <= 0
        error('generate_volcano:invalidEruptionRate', ...
            'params.eruption_rate must be a positive scalar. Got: %g', params.eruption_rate);
    end

    % Validate eruption_type
    if ~isfield(params, 'eruption_type')
        error('generate_volcano:missingEruptionType', 'params.eruption_type is required.');
    end
    if ~ischar(params.eruption_type) && ~isstring(params.eruption_type)
        error('generate_volcano:invalidEruptionType', ...
            'params.eruption_type must be a string (''tremor'' or ''explosive'').');
    end
    eruption_type = char(params.eruption_type);
    if ~strcmp(eruption_type, 'tremor') && ~strcmp(eruption_type, 'explosive')
        error('generate_volcano:invalidEruptionType', ...
            'params.eruption_type must be ''tremor'' or ''explosive''. Got: ''%s''.', eruption_type);
    end

    % Extract sample rate (default 100 Hz)
    if isfield(source_config, 'sample_rate') && ~isempty(source_config.sample_rate)
        fs = source_config.sample_rate;
    else
        fs = 100;
    end

    if ~isnumeric(fs) || ~isscalar(fs) || fs < 10 || fs > 1000
        error('generate_volcano:invalidSampleRate', ...
            'sample_rate must be in [10, 1000] Hz. Got: %.2f.', fs);
    end

    % Validate duration
    if ~isfield(source_config, 'duration')
        error('generate_volcano:missingDuration', ...
            'source_config.duration is required.');
    end
    if ~isnumeric(source_config.duration) || ~isscalar(source_config.duration) || source_config.duration <= 0
        error('generate_volcano:invalidDuration', ...
            'source_config.duration must be a positive numeric scalar.');
    end
    total_duration = source_config.duration;

    %% Extract physical parameters
    D = params.vent_diameter;       % Vent diameter (m)
    Q = params.eruption_rate;       % Volumetric eruption rate (m^3/s)

    %% Generate time vector
    dt = 1 / fs;
    t = 0:dt:(total_duration - dt);
    N_samples = length(t);

    %% Generate waveform based on eruption type
    if strcmp(eruption_type, 'tremor')
        pressure = generate_tremor(t, N_samples, D, Q, fs);
        model_name = 'Helmholtz Resonator';
    else
        pressure = generate_explosive(t, N_samples, D, Q, fs);
        model_name = 'Acoustic Monopole-Dipole';
    end

    %% Build output waveform struct
    waveform.pressure = pressure;
    waveform.time = t;
    waveform.sample_rate = fs;
    waveform.source_type = 'volcano';
    waveform.params = params;
    waveform.metadata.model = model_name;
    waveform.metadata.generated = datestr(now, 'yyyy-mm-dd HH:MM:SS');
    waveform.metadata.vent_diameter_m = D;
    waveform.metadata.eruption_rate_m3s = Q;
    waveform.metadata.eruption_type = eruption_type;
    waveform.metadata.units = 'SI (Pa, s, Hz)';

end

%% ========================================================================
%  HELMHOLTZ RESONATOR MODEL (Tremor Mode)
% =========================================================================
function pressure = generate_tremor(t, N_samples, D, Q, fs)
% Generates quasi-periodic volcanic tremor using Helmholtz resonator physics.
%
% Resonant frequency: f = (c / (2*pi)) * sqrt(A / (V * L))
%   A = pi * (D/2)^2       (vent cross-section area)
%   V = (4/3) * pi * D^3   (cavity volume estimate)
%   L = D                   (effective neck length)
%   c = 400 m/s             (speed of sound in volcanic gas)

    % Physical constants for volcanic gas
    c_gas = 400;    % Speed of sound in hot volcanic gas (m/s)

    % Vent geometry
    A = pi * (D / 2)^2;            % Vent cross-section area (m^2)
    V = (4/3) * pi * D^3;          % Cavity volume estimate (m^3)
    L = D;                          % Effective neck length (m)

    % Helmholtz resonant frequency
    f_res = (c_gas / (2 * pi)) * sqrt(A / (V * L));

    % Amplitude scaling: pressure amplitude scales with eruption rate
    % Reference: ~10 Pa at Q = 1000 m^3/s for typical volcanic tremor
    Q_ref = 1000;       % Reference eruption rate (m^3/s)
    P_ref = 10;         % Reference pressure amplitude (Pa)
    P_amp = P_ref * (Q / Q_ref);

    % Generate quasi-periodic oscillation at resonant frequency
    % Primary oscillation
    primary = sin(2 * pi * f_res * t);

    % Amplitude modulation: slow fluctuation to simulate unsteady gas flow
    % and cavity resonance variations (adds realism)
    f_mod = 0.1;        % Modulation frequency (Hz)
    mod_depth = 0.3;    % Modulation depth (0-1)
    am_envelope = 1 + mod_depth * sin(2 * pi * f_mod * t);

    % Add harmonic content (2nd and 3rd harmonics typical of Helmholtz systems)
    harmonic2 = 0.3 * sin(2 * pi * 2 * f_res * t);
    harmonic3 = 0.1 * sin(2 * pi * 3 * f_res * t);

    % Add slight randomness for realism (band-limited noise)
    rng_state = rng;  % Save state
    rng(42);          % Reproducible randomness
    noise = 0.05 * randn(1, N_samples);
    rng(rng_state);   % Restore state

    % Low-pass filter the noise to keep it in the infrasonic band
    if fs > 20
        [b_lp, a_lp] = butter(2, min(2 * f_res, fs/2 - 1) / (fs/2), 'low');
        noise = filter(b_lp, a_lp, noise);
    end

    % Composite tremor signal
    composite = am_envelope .* (primary + harmonic2 + harmonic3) + noise;

    % Scale to target amplitude
    peak_raw = max(abs(composite));
    if peak_raw > 0
        pressure = P_amp * (composite / peak_raw);
    else
        pressure = zeros(1, N_samples);
    end

end

%% ========================================================================
%  ACOUSTIC MONOPOLE-DIPOLE MODEL (Explosive Mode)
% =========================================================================
function pressure = generate_explosive(t, N_samples, D, Q, ~)
% Generates impulsive volcanic explosion waveform using Monopole-Dipole model.
%
% Monopole pressure: P_monopole = rho * Q_dot / (4*pi*r)
%   where Q_dot = eruption_rate, r = 1000 m (reference distance)
% Dipole adds directional asymmetry (smaller amplitude).
% Produces impulsive waveforms with Gaussian pulse envelope and
% low-frequency content.

    % Physical constants
    rho_air = 1.225;    % Air density at sea level (kg/m^3) - reference
    r_ref = 1000;       % Reference distance (m)

    % Monopole source pressure amplitude
    % P_monopole = rho * Q_dot / (4*pi*r)
    P_monopole = rho_air * Q / (4 * pi * r_ref);

    % Dipole contribution (directional asymmetry, smaller amplitude)
    % Typically 20-40% of monopole for volcanic sources
    dipole_fraction = 0.3;
    P_dipole = dipole_fraction * P_monopole;

    % Gaussian pulse envelope parameters
    % Characteristic timescale scales with vent diameter
    tau_pulse = D / 400;            % Pulse width ~ D / c_gas (seconds)
    tau_pulse = max(tau_pulse, 0.1); % Minimum 0.1 s for numerical stability

    % Generate impulsive waveform with Gaussian envelope
    % Place the main pulse at 10% into the waveform
    t_onset = 0.1 * t(end);

    % Monopole: Gaussian pulse with low-frequency oscillation
    % Low-frequency content characteristic of volcanic explosions (0.5-2 Hz)
    f_low = 0.5;    % Dominant frequency (Hz)
    gaussian_env = exp(-((t - t_onset) / tau_pulse).^2);

    % Monopole waveform: impulsive onset with low-frequency ringing
    monopole = P_monopole * gaussian_env .* cos(2 * pi * f_low * (t - t_onset));

    % Ensure causal: zero before onset
    monopole(t < (t_onset - 3 * tau_pulse)) = 0;

    % Dipole waveform: derivative-like shape (delayed, opposite polarity lobe)
    % Dipole has a time-derivative character relative to monopole
    t_dipole_delay = 2 * tau_pulse;  % Dipole arrives slightly after monopole
    gaussian_env_dipole = exp(-((t - t_onset - t_dipole_delay) / tau_pulse).^2);
    dipole = -P_dipole * gaussian_env_dipole .* cos(2 * pi * f_low * (t - t_onset - t_dipole_delay));
    dipole(t < (t_onset - 3 * tau_pulse)) = 0;

    % Combined monopole-dipole pressure waveform
    pressure = monopole + dipole;

    % Add exponential decay envelope after the main pulse
    decay_mask = t > t_onset;
    decay_env = ones(1, N_samples);
    decay_env(decay_mask) = exp(-(t(decay_mask) - t_onset) / (5 * tau_pulse));
    pressure = pressure .* decay_env;

end
