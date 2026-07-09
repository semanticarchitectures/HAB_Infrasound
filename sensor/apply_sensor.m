function sensor_output = apply_sensor(incident_signal, sensor_config)
% APPLY_SENSOR Models AMBA-1 sensor response including filtering, noise, ADC, and clipping.
%
% Implements the AMBA-1 stratospheric infrasound sensor signal chain:
%   1. 2nd-order Butterworth bandpass filter (0.05-20 Hz) with >=12 dB/octave roll-off
%   2. Three-element micro-barometer triad replication
%   3. Electronic thermal noise injection (white Gaussian, PSD = (0.002)^2 Pa^2/Hz)
%   4. 24-bit ADC quantization noise
%   5. Dynamic range saturation/clipping at 200 Pa
%   6. SNR computation
%   7. Telemetry rate computation (24-bit x 100 Hz x 3 channels = 7.2 kbps)
%
% Input:
%   incident_signal - struct with fields:
%     .pressure    - [1 x N] double, Pascals (incident acoustic pressure)
%     .time        - [1 x N] double, seconds
%     .sample_rate - scalar Hz
%
%   sensor_config - struct (all fields optional, defaults applied):
%     .freq_low         - scalar Hz (default 0.05)
%     .freq_high        - scalar Hz (default 20)
%     .filter_order     - scalar (default 2, Butterworth order)
%     .noise_floor_Pa   - scalar (default 0.002)
%     .dynamic_range_dB - scalar (default 100)
%     .sample_rate      - scalar Hz (default 100)
%     .adc_bits         - scalar (default 24)
%     .num_channels     - scalar (default 3)
%     .triad_spacing    - scalar meters (inter-element spacing, default 1.0)
%
% Output:
%   sensor_output (struct):
%     .pressure_filtered   - [num_channels x N] double, Pascals (per channel)
%     .time                - [1 x N] double, seconds
%     .snr_dB              - scalar (output SNR in dB)
%     .noise_psd           - scalar Pa^2/Hz (total noise PSD)
%     .clipped             - logical (true if saturation occurred)
%     .telemetry_rate_kbps - scalar (data rate in kbps)
%
% Physics:
%   - Butterworth bandpass: 2nd-order gives 12 dB/octave roll-off (6 dB/octave/pole x 2 poles)
%   - Triad geometry: three micro-barometers with configurable inter-element spacing
%     enables direction-of-arrival computation via wavefront time delays
%   - Noise floor: 0.002 Pa at 1 Hz, modeled as flat electronic PSD = (0.002)^2 Pa^2/Hz
%   - Dynamic range: 100 dB => max pressure = noise_floor * 10^(100/20) = 200 Pa
%   - ADC: 24-bit quantization over full dynamic range
%   - Telemetry: 24 bits x 100 Hz x 3 channels = 7200 bps = 7.2 kbps
%
% Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8

    %% Apply defaults to sensor_config
    if nargin < 2 || isempty(sensor_config)
        sensor_config = struct();
    end

    if ~isfield(sensor_config, 'freq_low')
        sensor_config.freq_low = 0.05;
    end
    if ~isfield(sensor_config, 'freq_high')
        sensor_config.freq_high = 20;
    end
    if ~isfield(sensor_config, 'filter_order')
        sensor_config.filter_order = 2;
    end
    if ~isfield(sensor_config, 'noise_floor_Pa')
        sensor_config.noise_floor_Pa = 0.002;
    end
    if ~isfield(sensor_config, 'dynamic_range_dB')
        sensor_config.dynamic_range_dB = 100;
    end
    if ~isfield(sensor_config, 'sample_rate')
        sensor_config.sample_rate = 100;
    end
    if ~isfield(sensor_config, 'adc_bits')
        sensor_config.adc_bits = 24;
    end
    if ~isfield(sensor_config, 'num_channels')
        sensor_config.num_channels = 3;
    end
    if ~isfield(sensor_config, 'triad_spacing')
        sensor_config.triad_spacing = 1.0;
    end

    %% Input validation
    if ~isfield(incident_signal, 'pressure') || ~isfield(incident_signal, 'time')
        error('apply_sensor:invalidInput', ...
            'incident_signal must have .pressure and .time fields.');
    end
    if sensor_config.freq_low <= 0
        error('apply_sensor:invalidParam', ...
            'freq_low must be positive. Got %.4f.', sensor_config.freq_low);
    end
    if sensor_config.freq_high <= sensor_config.freq_low
        error('apply_sensor:invalidParam', ...
            'freq_high must be greater than freq_low. Got freq_high=%.4f, freq_low=%.4f.', ...
            sensor_config.freq_high, sensor_config.freq_low);
    end
    if sensor_config.filter_order < 1
        error('apply_sensor:invalidParam', ...
            'filter_order must be >= 1. Got %d.', sensor_config.filter_order);
    end

    %% Determine sample rate from incident signal or config
    if isfield(incident_signal, 'sample_rate')
        fs = incident_signal.sample_rate;
    else
        fs = sensor_config.sample_rate;
    end

    N = length(incident_signal.pressure);

    %% 1. Design Butterworth bandpass filter (Requirement 3.1)
    % 2nd-order Butterworth bandpass provides 12 dB/octave roll-off outside passband
    % (each pole contributes 6 dB/octave, 2 poles = 12 dB/octave)
    nyquist = fs / 2;
    f_low_norm = sensor_config.freq_low / nyquist;
    f_high_norm = sensor_config.freq_high / nyquist;

    % Clamp normalized frequencies to valid range (0, 1)
    f_low_norm = max(f_low_norm, 1e-6);
    f_high_norm = min(f_high_norm, 1 - 1e-6);

    [b, a] = butter(sensor_config.filter_order, [f_low_norm, f_high_norm], 'bandpass');

    %% 2. Apply bandpass filter to incident signal
    pressure_filtered = filter(b, a, incident_signal.pressure);

    %% 3. Replicate across triad channels (Requirement 3.8)
    % Three-element micro-barometer triad with configurable inter-element spacing.
    % Each channel receives the same filtered signal for now; direction-of-arrival
    % computation will use the triad_spacing to compute wavefront time delays
    % between channels based on incident azimuth.
    pressure_channels = repmat(pressure_filtered, sensor_config.num_channels, 1);

    %% 4. Electronic thermal noise injection (Requirement 3.2, 3.5)
    % Electronic noise floor: flat white Gaussian PSD = (noise_floor_Pa)^2 Pa^2/Hz
    % across the full sensor passband. This is a physically realistic model of
    % thermal Johnson-Nyquist noise in the sensor electronics.
    noise_psd = sensor_config.noise_floor_Pa^2;  % Pa^2/Hz (e.g., (0.002)^2 = 4e-6)

    % Compute total electronic noise power within sensor bandwidth
    bandwidth = sensor_config.freq_high - sensor_config.freq_low;  % Hz
    noise_sigma = sqrt(noise_psd * bandwidth);  % Pa RMS

    % Generate white Gaussian thermal noise for each channel
    thermal_noise = noise_sigma * randn(sensor_config.num_channels, N);

    % Add electronic noise to filtered signal
    pressure_channels = pressure_channels + thermal_noise;

    %% 5. ADC quantization (Requirement 3.4)
    % 24-bit ADC sampling at 100 Hz across 3 channels.
    % Quantization noise is uniformly distributed with amplitude = LSB.
    % Variance of uniform quantization noise: lsb^2 / 12
    saturation_Pa = sensor_config.noise_floor_Pa * 10^(sensor_config.dynamic_range_dB / 20);
    num_levels = 2^sensor_config.adc_bits;
    lsb_Pa = (2 * saturation_Pa) / num_levels;  % LSB pressure resolution

    % Quantize by rounding to nearest LSB (mid-tread quantizer)
    pressure_channels = round(pressure_channels / lsb_Pa) * lsb_Pa;

    % Quantization noise power: uniform distribution with amplitude = LSB
    % For a uniform quantizer, noise variance = lsb^2 / 12
    quantization_noise_power = lsb_Pa^2 / 12;  % Pa^2

    %% 6. Dynamic range clipping (Requirement 3.3, 3.7)
    % Dynamic range: 100 dB => max measurable pressure = noise_floor * 10^(100/20) = 200 Pa
    % Signal clipping: clamp output at +/- saturation threshold
    clipped = any(abs(pressure_channels(:)) >= saturation_Pa);
    pressure_channels = max(min(pressure_channels, saturation_Pa), -saturation_Pa);

    %% 7. SNR computation (Requirement 3.6)
    % Compute output SNR in dB comparing filtered signal power to TOTAL noise
    % power (electronic thermal + quantization + platform noise) within passband.
    %
    % Signal power: mean square of the bandpass-filtered incident pressure
    signal_power = mean(pressure_filtered.^2);

    % Electronic noise power within passband
    electronic_noise_power = noise_sigma^2;  % = noise_psd * bandwidth

    % Total noise power = electronic + quantization + platform noise (if present)
    total_noise_power = electronic_noise_power + quantization_noise_power;

    % Include platform noise power if provided in incident_signal
    if isfield(incident_signal, 'platform_noise')
        % Filter platform noise through sensor bandpass to get in-band component
        platform_noise_filtered = filter(b, a, incident_signal.platform_noise);
        platform_noise_power = mean(platform_noise_filtered.^2);
        total_noise_power = total_noise_power + platform_noise_power;
    end

    if total_noise_power > 0 && signal_power > 0
        snr_dB = 10 * log10(signal_power / total_noise_power);
    else
        snr_dB = 0;
    end

    %% 8. Telemetry rate computation
    % 24 bits x sample_rate Hz x num_channels channels
    telemetry_rate_kbps = (sensor_config.adc_bits * fs * sensor_config.num_channels) / 1000;

    %% Assemble output struct
    sensor_output.pressure_filtered = pressure_channels;
    sensor_output.time = incident_signal.time;
    sensor_output.snr_dB = snr_dB;
    sensor_output.noise_psd = noise_psd;
    sensor_output.clipped = clipped;
    sensor_output.telemetry_rate_kbps = telemetry_rate_kbps;

end
