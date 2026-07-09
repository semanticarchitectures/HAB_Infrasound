function waveform = generate_earthquake(source_config)
% GENERATE_EARTHQUAKE Generates earthquake infrasound waveform using
% Rayleigh-Wave-to-Acoustic Coupling.
%
% Physics Model: Rayleigh-Wave-to-Acoustic Coupling
%   Earthquakes generate Rayleigh surface waves that couple vertically into
%   the atmosphere. The acoustic pressure is proportional to:
%       P = rho * c * v_z
%   where:
%       rho = air density (1.225 kg/m^3 at sea level)
%       c   = speed of sound (343 m/s at sea level)
%       v_z = vertical ground velocity (m/s)
%
%   Spectral content is concentrated below 1 Hz (Rayleigh waves have
%   typical periods of 5-50 seconds, i.e., 0.02-0.2 Hz).
%
% Input:
%   source_config (struct):
%     .type         - string: must be 'earthquake'
%     .params       - struct with fields:
%       .vertical_ground_velocity - scalar > 0: vertical ground velocity in m/s
%     .sample_rate  - (optional) scalar Hz (default 100, range 10-1000)
%     .duration     - scalar seconds (must be > 0)
%
% Output:
%   waveform (struct):
%     .pressure    - [1 x N] double, Pascals
%     .time        - [1 x N] double, seconds
%     .sample_rate - scalar Hz
%     .source_type - 'earthquake'
%     .params      - struct (copy of input params for traceability)
%     .metadata    - struct with generation info
%
% Model: Rayleigh-Wave-to-Acoustic Coupling
% Reference: Mutschlecner & Whitaker, "Infrasound from Earthquakes" (2005)
%
% All units SI: Pascals, meters, seconds.
%
% See also: generate_source, validate_source_config

    %% Input validation
    if ~isstruct(source_config)
        error('generate_earthquake:invalidInput', 'source_config must be a struct.');
    end

    if ~isfield(source_config, 'params') || ~isstruct(source_config.params)
        error('generate_earthquake:missingParams', 'source_config.params must be a struct.');
    end

    params = source_config.params;

    % Validate vertical_ground_velocity
    if ~isfield(params, 'vertical_ground_velocity')
        error('generate_earthquake:missingVelocity', ...
            'params.vertical_ground_velocity is required.');
    end

    if ~isnumeric(params.vertical_ground_velocity) || ~isscalar(params.vertical_ground_velocity)
        error('generate_earthquake:invalidVelocity', ...
            'params.vertical_ground_velocity must be a numeric scalar.');
    end

    if params.vertical_ground_velocity <= 0
        error('generate_earthquake:invalidVelocity', ...
            'params.vertical_ground_velocity must be > 0. Got %.6g.', ...
            params.vertical_ground_velocity);
    end

    % Extract sample rate (default 100 Hz)
    if isfield(source_config, 'sample_rate') && ~isempty(source_config.sample_rate)
        fs = source_config.sample_rate;
    else
        fs = 100;
    end

    if ~isnumeric(fs) || ~isscalar(fs) || fs < 10 || fs > 1000
        error('generate_earthquake:invalidSampleRate', ...
            'sample_rate must be in [10, 1000] Hz. Got %.2f.', fs);
    end

    % Extract duration
    if ~isfield(source_config, 'duration') || ~isnumeric(source_config.duration) || ...
            ~isscalar(source_config.duration) || source_config.duration <= 0
        error('generate_earthquake:invalidDuration', ...
            'source_config.duration must be a positive numeric scalar.');
    end
    total_duration = source_config.duration;

    %% Extract physical parameters
    v_z = params.vertical_ground_velocity;  % Vertical ground velocity (m/s)

    %% Physical constants for Rayleigh-Wave-to-Acoustic Coupling
    rho = 1.225;    % Air density at sea level (kg/m^3)
    c = 343;        % Speed of sound at sea level (m/s)

    %% Compute peak acoustic pressure from coupling relation
    % P_peak = rho * c * v_z
    P_peak = rho * c * v_z;

    %% Generate time vector
    dt = 1 / fs;
    t = 0:dt:(total_duration - dt);
    N_samples = length(t);

    %% Generate sub-1 Hz waveform with realistic earthquake spectral shape
    % Rayleigh waves have typical periods of 5-50 seconds (0.02-0.2 Hz)
    % We generate spectrally shaped noise concentrated in this band

    % Generate white noise in frequency domain
    noise = randn(1, N_samples);

    % Compute FFT of noise
    N_fft = N_samples;
    freq = (0:N_fft-1) * (fs / N_fft);

    % Create spectral shaping filter for earthquake-like content
    % Peak energy around 0.05-0.15 Hz (Rayleigh wave band)
    % Gaussian spectral envelope centered at ~0.1 Hz with sigma ~0.05 Hz
    f_center = 0.1;     % Center frequency (Hz) - typical Rayleigh wave
    f_sigma = 0.05;     % Spectral width (Hz)

    % Build spectral shaping function (Gaussian envelope in frequency domain)
    spectral_shape = exp(-((freq - f_center).^2) / (2 * f_sigma^2));
    % Mirror for negative frequencies
    spectral_shape = spectral_shape + exp(-((freq - (fs - f_center)).^2) / (2 * f_sigma^2));

    % Apply spectral shaping in frequency domain
    noise_fft = fft(noise);
    shaped_fft = noise_fft .* spectral_shape;
    shaped_signal = real(ifft(shaped_fft));

    %% Apply lowpass filter at 1 Hz to guarantee sub-1 Hz spectral content
    % Use 4th-order Butterworth lowpass at 1 Hz
    f_cutoff = 1.0;  % Hz
    [b_lp, a_lp] = butter(4, f_cutoff / (fs / 2), 'low');
    filtered_signal = filter(b_lp, a_lp, shaped_signal);

    %% Apply earthquake amplitude envelope (onset and decay)
    % Earthquake infrasound has a characteristic buildup and long decay
    % Model: rapid onset (first 10% of duration), sustained (middle 40%),
    % gradual decay (last 50%)
    t_onset = 0.10 * total_duration;   % Onset phase duration
    t_sustain = 0.40 * total_duration; % Sustained phase duration
    % Remaining is decay phase

    envelope = zeros(1, N_samples);
    for i = 1:N_samples
        ti = t(i);
        if ti < t_onset
            % Rapid buildup: raised cosine onset
            envelope(i) = 0.5 * (1 - cos(pi * ti / t_onset));
        elseif ti < (t_onset + t_sustain)
            % Sustained: full amplitude
            envelope(i) = 1.0;
        else
            % Exponential decay
            t_decay_start = t_onset + t_sustain;
            t_remaining = total_duration - t_decay_start;
            tau_decay = t_remaining / 3.0;  % Decay time constant
            envelope(i) = exp(-(ti - t_decay_start) / tau_decay);
        end
    end

    % Apply envelope to filtered signal
    enveloped_signal = filtered_signal .* envelope;

    %% Scale amplitude based on ground velocity coupling
    % Normalize the shaped signal to unit peak, then scale by P_peak
    max_amp = max(abs(enveloped_signal));
    if max_amp > 0
        pressure = (enveloped_signal / max_amp) * P_peak;
    else
        pressure = zeros(1, N_samples);
    end

    %% Build output waveform struct
    waveform.pressure = pressure;
    waveform.time = t;
    waveform.sample_rate = fs;
    waveform.source_type = 'earthquake';
    waveform.params = params;
    waveform.metadata = struct( ...
        'model', 'Rayleigh-Wave-to-Acoustic Coupling', ...
        'generated', datestr(now, 'yyyy-mm-dd HH:MM:SS'), ...
        'peak_pressure_Pa', P_peak, ...
        'vertical_ground_velocity_ms', v_z, ...
        'air_density_kgm3', rho, ...
        'sound_speed_ms', c, ...
        'spectral_center_Hz', f_center, ...
        'spectral_width_Hz', f_sigma, ...
        'lowpass_cutoff_Hz', f_cutoff, ...
        'units', 'SI (Pa, s, Hz)' ...
    );

end
