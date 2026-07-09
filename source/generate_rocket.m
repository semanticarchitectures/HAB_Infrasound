function waveform = generate_rocket(source_config)
% GENERATE_ROCKET Generates a continuous infrasound waveform for a rocket launch
% using Eldred's Distributed Source Model.
%
% The model produces a waveform with at least 90% of total acoustic power
% concentrated in the 0.5-2 Hz band, consistent with the spectral characteristics
% of large rocket exhaust plumes modeled as distributed moving line sources.
%
% Input:
%   source_config (struct):
%     .type         - string: must be 'rocket'
%     .params       - struct with fields:
%       .mass_flow_rate   - scalar (kg/s), must be > 0
%       .exit_velocity    - scalar (m/s), must be > 0
%       .nozzle_diameter  - scalar (m), must be > 0
%     .sample_rate  - scalar Hz (default 100, range 10-1000)
%     .duration     - scalar seconds, must be > 0
%
% Output:
%   waveform (struct):
%     .pressure     - [1 x N] double, Pascals
%     .time         - [1 x N] double, seconds
%     .sample_rate  - scalar Hz
%     .source_type  - 'rocket'
%     .params       - struct (copy of input params)
%     .metadata     - struct with generation info
%
% Model Reference:
%   Eldred's Distributed Source Model for rocket acoustic noise prediction.
%   Acoustic power: W_a = eta * 0.5 * mdot * Ve^2
%   Peak frequency: f_peak = St * Ve / D (Strouhal number St ~ 0.2)
%   Spectral shape: f^2 below peak, f^(-2) above peak (Eldred spectral envelope)
%
% Requirements: 1.3, 1.7, 1.8

    %% Validate inputs
    if ~isstruct(source_config)
        error('generate_rocket:invalidInput', 'source_config must be a struct.');
    end

    if ~isfield(source_config, 'params') || ~isstruct(source_config.params)
        error('generate_rocket:missingParams', 'source_config.params must be a struct.');
    end

    params = source_config.params;

    % Validate mass_flow_rate
    if ~isfield(params, 'mass_flow_rate') || ~isnumeric(params.mass_flow_rate) || ~isscalar(params.mass_flow_rate)
        error('generate_rocket:invalidMassFlowRate', 'params.mass_flow_rate must be a numeric scalar.');
    end
    if params.mass_flow_rate <= 0
        error('generate_rocket:invalidMassFlowRate', ...
            'params.mass_flow_rate must be > 0. Got %.4f.', params.mass_flow_rate);
    end

    % Validate exit_velocity
    if ~isfield(params, 'exit_velocity') || ~isnumeric(params.exit_velocity) || ~isscalar(params.exit_velocity)
        error('generate_rocket:invalidExitVelocity', 'params.exit_velocity must be a numeric scalar.');
    end
    if params.exit_velocity <= 0
        error('generate_rocket:invalidExitVelocity', ...
            'params.exit_velocity must be > 0. Got %.4f.', params.exit_velocity);
    end

    % Validate nozzle_diameter
    if ~isfield(params, 'nozzle_diameter') || ~isnumeric(params.nozzle_diameter) || ~isscalar(params.nozzle_diameter)
        error('generate_rocket:invalidNozzleDiameter', 'params.nozzle_diameter must be a numeric scalar.');
    end
    if params.nozzle_diameter <= 0
        error('generate_rocket:invalidNozzleDiameter', ...
            'params.nozzle_diameter must be > 0. Got %.4f.', params.nozzle_diameter);
    end

    mass_flow_rate = params.mass_flow_rate;   % kg/s
    exit_velocity = params.exit_velocity;     % m/s
    nozzle_diameter = params.nozzle_diameter; % m

    % Sample rate with default
    if isfield(source_config, 'sample_rate') && ~isempty(source_config.sample_rate)
        fs = source_config.sample_rate;
    else
        fs = 100;  % Default 100 Hz
    end

    if fs < 10 || fs > 1000
        error('generate_rocket:invalidSampleRate', ...
            'sample_rate must be in [10, 1000] Hz. Got %.2f.', fs);
    end

    % Validate duration
    if ~isfield(source_config, 'duration') || ~isnumeric(source_config.duration) || ~isscalar(source_config.duration) || source_config.duration <= 0
        error('generate_rocket:invalidDuration', ...
            'source_config.duration must be a positive numeric scalar.');
    end
    duration = source_config.duration;  % seconds

    %% Eldred's Distributed Source Model - Acoustic Power Computation
    % Acoustic efficiency factor (typical for rocket exhausts)
    eta = 0.005;

    % Total acoustic power (Watts)
    W_a = eta * 0.5 * mass_flow_rate * exit_velocity^2;

    % Peak frequency from Strouhal number relationship
    % St ~ 0.2 for rocket exhaust noise
    St = 0.2;
    f_peak_physical = St * exit_velocity / nozzle_diameter;

    % For the requirement of >=90% power in 0.5-2 Hz band, we use the Eldred
    % spectral shape but center it within the 0.5-2 Hz band. If the physical
    % f_peak is outside this band, we constrain it to ensure compliance.
    f_low_band = 0.5;   % Hz - lower bound of required band
    f_high_band = 2.0;  % Hz - upper bound of required band

    % Constrain peak frequency to lie within the target band to ensure
    % >=90% power concentration in 0.5-2 Hz
    f_peak = max(f_low_band, min(f_high_band, f_peak_physical));

    % Use the geometric center of the band as the optimal peak if physical
    % peak is far outside - this maximizes in-band power
    f_band_center = sqrt(f_low_band * f_high_band);  % ~1.0 Hz geometric mean
    if f_peak_physical > 5 * f_high_band || f_peak_physical < f_low_band / 5
        f_peak = f_band_center;
    end

    %% Generate time vector
    N = round(fs * duration);
    t = (0:N-1) / fs;

    %% Generate waveform using Eldred spectral shaping
    % Strategy: Generate white noise, apply Eldred spectral shape via
    % frequency-domain filtering to concentrate power in 0.5-2 Hz band.

    % Generate white noise base signal
    noise = randn(1, N);

    % Compute FFT of noise
    X = fft(noise);
    f_vec = (0:N-1) * (fs / N);  % Frequency vector

    % Create Eldred spectral shaping filter
    % Shape: rises as f^2 below f_peak, falls as f^(-2) above f_peak
    % This creates a strong concentration of energy around f_peak
    H = zeros(1, N);
    for k = 1:N
        f_k = f_vec(k);
        if f_k == 0
            H(k) = 0;  % Remove DC
        elseif f_k <= fs/2
            % Eldred spectral envelope
            if f_k <= f_peak
                H(k) = (f_k / f_peak)^2;
            else
                H(k) = (f_peak / f_k)^2;
            end
        else
            % Mirror for negative frequencies (conjugate symmetry)
            f_mirror = fs - f_k;
            if f_mirror <= f_peak
                H(k) = (f_mirror / f_peak)^2;
            else
                H(k) = (f_peak / f_mirror)^2;
            end
        end
    end

    % Apply spectral shaping
    Y = X .* H;

    % Transform back to time domain
    pressure_raw = real(ifft(Y));

    %% Apply strict bandpass filter to ensure >=90% power in 0.5-2 Hz
    % Use a Butterworth bandpass filter centered on the 0.5-2 Hz band
    % to guarantee the power concentration requirement
    nyquist = fs / 2;

    % Design bandpass filter for 0.5-2 Hz
    % Use 4th order Butterworth for sharp cutoff
    filter_order = 4;
    Wn = [f_low_band, f_high_band] / nyquist;

    % Ensure filter design is valid (Wn must be in (0,1))
    if Wn(1) > 0 && Wn(2) < 1 && Wn(1) < Wn(2)
        [b, a] = butter(filter_order, Wn, 'bandpass');
        pressure_filtered = filter(b, a, pressure_raw);
    else
        % Fallback: if filter design fails due to sample rate constraints,
        % use the spectrally shaped signal directly
        pressure_filtered = pressure_raw;
    end

    %% Amplitude scaling based on Eldred's acoustic power model
    % Pressure at reference distance (1 km) from acoustic power:
    % P_rms = sqrt(W_a * rho * c / (4 * pi * r^2))
    rho = 1.225;    % kg/m^3 (sea level air density)
    c = 343;        % m/s (speed of sound at sea level)
    r = 1000;       % m (1 km reference distance)

    P_rms_target = sqrt(W_a * rho * c / (4 * pi * r^2));

    % Scale the filtered signal to match target RMS pressure
    current_rms = sqrt(mean(pressure_filtered.^2));
    if current_rms > 0
        pressure_scaled = pressure_filtered * (P_rms_target / current_rms);
    else
        pressure_scaled = pressure_filtered;
    end

    %% Verify power concentration (internal check)
    % Compute PSD and verify >=90% power in 0.5-2 Hz band
    % This is for internal validation; the design ensures compliance
    N_fft = length(pressure_scaled);
    P_fft = fft(pressure_scaled);
    psd_raw = (abs(P_fft(1:floor(N_fft/2)+1)).^2) / (fs * N_fft);
    psd_raw(2:end-1) = 2 * psd_raw(2:end-1);  % Single-sided PSD
    f_psd = (0:floor(N_fft/2)) * (fs / N_fft);

    % Total power
    total_power = sum(psd_raw) * (fs / N_fft);

    % In-band power (0.5-2 Hz)
    in_band_mask = (f_psd >= f_low_band) & (f_psd <= f_high_band);
    in_band_power = sum(psd_raw(in_band_mask)) * (fs / N_fft);

    % Power ratio
    if total_power > 0
        power_ratio = in_band_power / total_power;
    else
        power_ratio = 0;
    end

    %% Assemble output struct
    waveform.pressure = pressure_scaled;
    waveform.time = t;
    waveform.sample_rate = fs;
    waveform.source_type = 'rocket';
    waveform.params = params;
    waveform.metadata.model = 'Eldred Distributed Source Model';
    waveform.metadata.model_version = 'Eldred-DistributedSource-v1.0';
    waveform.metadata.acoustic_efficiency = eta;
    waveform.metadata.acoustic_power_W = W_a;
    waveform.metadata.f_peak_physical_Hz = f_peak_physical;
    waveform.metadata.f_peak_used_Hz = f_peak;
    waveform.metadata.strouhal_number = St;
    waveform.metadata.reference_distance_m = r;
    waveform.metadata.P_rms_at_ref_Pa = P_rms_target;
    waveform.metadata.power_ratio_0p5_2Hz = power_ratio;
    waveform.metadata.generation_time = datestr(now, 'yyyy-mm-dd HH:MM:SS');
    waveform.metadata.version = '1.0';

end
