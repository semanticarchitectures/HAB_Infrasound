function detection_result = run_detection(sensor_output, detection_config)
% RUN_DETECTION Performs spectral analysis and SNR-based detection.
%
% Implements FFT-based power spectral density computation with configurable
% window length (Hanning window), overlap, and frequency resolution. Computes
% SNR per frequency band of interest by comparing in-band signal power to
% noise power derived from the sensor noise floor PSD.
%
% Input:
%   sensor_output    - struct from apply_sensor with:
%     .pressure_filtered - [num_channels x N] double, Pascals
%     .time              - [1 x N] double, seconds
%     .noise_psd         - scalar Pa^2/Hz (total noise PSD from sensor model)
%
%   detection_config - struct:
%     .threshold_dB      - scalar (0-40 dB) detection threshold
%     .bands_of_interest - [B x 2] double, Hz (each row = [f_low, f_high])
%     .fft_window_length - scalar samples (>=1024)
%     .fft_overlap_pct   - scalar (0-75) percent overlap between segments
%
% Output:
%   detection_result (struct):
%     .detected          - logical (always false in this task; threshold logic in 7.2)
%     .events            - struct array: .timestamp, .band, .snr_dB, .peak_psd
%     .max_snr_dB        - scalar (maximum SNR across all bands)
%     .max_snr_band      - [1 x 2] Hz (band with maximum SNR)
%     .psd               - struct: .values [1xF], .frequencies [1xF]
%
% Algorithm:
%   1. Extract first channel from sensor_output.pressure_filtered
%   2. Compute PSD using overlapping Hanning-windowed FFT segments
%      - segment_length = fft_window_length
%      - hop = segment_length * (1 - overlap/100)
%      - PSD = mean(|FFT(windowed_segment)|^2) / (fs * sum(window.^2))
%   3. Frequency resolution: df = fs / fft_window_length
%   4. For each band of interest:
%      - Extract PSD values in band [f_low, f_high]
%      - Compute signal power = sum(PSD_in_band) * df
%      - Compute noise power = noise_psd * bandwidth
%      - Compute SNR = 10*log10(signal_power / noise_power)
%   5. For each band, compare SNR to detection_config.threshold_dB
%      - If any band exceeds threshold: detected = true, record event(s)
%      - Event timestamp resolved to FFT hop interval (signal midpoint)
%      - Event records: timestamp, band limits, SNR, peak PSD
%   6. If no band exceeds threshold: detected = false, report max_snr_dB
%   7. Record max_snr_dB across all bands
%   8. Return PSD values and frequencies
%
% Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 6.8

    %% Input validation
    if ~isstruct(sensor_output)
        error('run_detection:invalidInput', ...
            'sensor_output must be a struct.');
    end
    if ~isfield(sensor_output, 'pressure_filtered') || ...
       ~isfield(sensor_output, 'time') || ...
       ~isfield(sensor_output, 'noise_psd')
        error('run_detection:invalidInput', ...
            'sensor_output must have fields: pressure_filtered, time, noise_psd.');
    end
    if ~isstruct(detection_config)
        error('run_detection:invalidInput', ...
            'detection_config must be a struct.');
    end
    if ~isfield(detection_config, 'threshold_dB') || ...
       ~isfield(detection_config, 'bands_of_interest') || ...
       ~isfield(detection_config, 'fft_window_length') || ...
       ~isfield(detection_config, 'fft_overlap_pct')
        error('run_detection:invalidInput', ...
            'detection_config must have fields: threshold_dB, bands_of_interest, fft_window_length, fft_overlap_pct.');
    end

    % Validate detection config parameters
    if detection_config.fft_window_length < 1024
        error('run_detection:invalidParam', ...
            'fft_window_length must be >= 1024 samples. Got %d.', ...
            detection_config.fft_window_length);
    end
    if detection_config.fft_overlap_pct < 0 || detection_config.fft_overlap_pct > 75
        error('run_detection:invalidParam', ...
            'fft_overlap_pct must be in [0, 75]. Got %.2f.', ...
            detection_config.fft_overlap_pct);
    end
    if detection_config.threshold_dB < 0 || detection_config.threshold_dB > 40
        error('run_detection:invalidParam', ...
            'threshold_dB must be in [0, 40]. Got %.2f.', ...
            detection_config.threshold_dB);
    end

    bands = detection_config.bands_of_interest;
    if ~isnumeric(bands) || size(bands, 2) ~= 2
        error('run_detection:invalidParam', ...
            'bands_of_interest must be a [B x 2] numeric matrix.');
    end

    %% 1. Extract signal for spectral analysis
    % Use first channel (row 1) from multi-channel pressure_filtered data
    pressure_data = sensor_output.pressure_filtered;
    if size(pressure_data, 1) > 1
        % Extract first channel
        signal = pressure_data(1, :);
    else
        signal = pressure_data(:)';
    end

    N = length(signal);
    time_vec = sensor_output.time;

    % Determine sample rate from time vector
    dt = time_vec(2) - time_vec(1);
    fs = 1 / dt;

    %% 2. Compute PSD using overlapping Hanning-windowed FFT segments
    segment_length = detection_config.fft_window_length;
    overlap_fraction = detection_config.fft_overlap_pct / 100;
    hop = round(segment_length * (1 - overlap_fraction));

    % Ensure hop is at least 1 sample
    hop = max(hop, 1);

    % Create Hanning window
    window = hanning(segment_length, 'periodic')';

    % Window normalization factor for PSD (accounts for window energy)
    % PSD = mean(|FFT(windowed_segment)|^2) / (fs * S2)
    % where S2 = sum(window.^2) is the window power normalization
    S2 = sum(window.^2);

    % Number of FFT points = segment length
    N_fft = segment_length;

    % Frequency resolution
    df = fs / N_fft;

    % Frequency vector (one-sided: 0 to fs/2)
    num_freq_bins = floor(N_fft / 2) + 1;
    frequencies = (0:(num_freq_bins - 1)) * df;

    % Compute PSD via Welch's method (averaged periodograms)
    psd_accumulator = zeros(1, num_freq_bins);
    num_segments = 0;

    start_idx = 1;
    while (start_idx + segment_length - 1) <= N
        % Extract segment
        segment = signal(start_idx:(start_idx + segment_length - 1));

        % Apply Hanning window
        windowed_segment = segment .* window;

        % Compute FFT
        fft_result = fft(windowed_segment, N_fft);

        % Compute one-sided power spectrum
        % For one-sided PSD, multiply by 2 for positive frequencies (except DC and Nyquist)
        power_spectrum = (abs(fft_result(1:num_freq_bins)).^2) / (fs * S2);

        % Double the one-sided spectrum (except DC and Nyquist)
        power_spectrum(2:end-1) = 2 * power_spectrum(2:end-1);

        % Accumulate
        psd_accumulator = psd_accumulator + power_spectrum;
        num_segments = num_segments + 1;

        % Advance by hop
        start_idx = start_idx + hop;
    end

    % Average across segments
    if num_segments > 0
        psd_values = psd_accumulator / num_segments;
    else
        % If signal is shorter than one segment, zero-pad and compute single segment
        padded_signal = zeros(1, segment_length);
        padded_signal(1:N) = signal;
        windowed_segment = padded_signal .* window;
        fft_result = fft(windowed_segment, N_fft);
        psd_values = (abs(fft_result(1:num_freq_bins)).^2) / (fs * S2);
        psd_values(2:end-1) = 2 * psd_values(2:end-1);
    end

    %% 3. Compute SNR for each band of interest
    noise_psd_level = sensor_output.noise_psd;  % Pa^2/Hz (flat noise floor)
    num_bands = size(bands, 1);

    band_snr_dB = zeros(1, num_bands);
    band_peak_psd = zeros(1, num_bands);

    for b = 1:num_bands
        f_low = bands(b, 1);
        f_high = bands(b, 2);

        % Find frequency indices within band [f_low, f_high]
        band_mask = (frequencies >= f_low) & (frequencies <= f_high);

        if ~any(band_mask)
            % No frequency bins fall within this band
            band_snr_dB(b) = -Inf;
            band_peak_psd(b) = 0;
            continue;
        end

        % Extract PSD values in band
        psd_in_band = psd_values(band_mask);

        % Signal power in band: integral of PSD over bandwidth
        signal_power = sum(psd_in_band) * df;

        % Noise power in band: noise_psd * bandwidth
        bandwidth = f_high - f_low;
        noise_power = noise_psd_level * bandwidth;

        % Compute SNR in dB
        if noise_power > 0 && signal_power > 0
            band_snr_dB(b) = 10 * log10(signal_power / noise_power);
        elseif signal_power <= 0
            band_snr_dB(b) = -Inf;
        else
            band_snr_dB(b) = Inf;
        end

        % Peak PSD value in band
        band_peak_psd(b) = max(psd_in_band);
    end

    %% 4. Find maximum SNR across all bands
    [max_snr_dB, max_idx] = max(band_snr_dB);
    max_snr_band = bands(max_idx, :);

    %% 5. Detection threshold logic (task 7.2)
    % Compare each band's SNR to the configurable threshold and declare
    % detection when any band exceeds it.
    %
    % Timestamp resolution: resolved to FFT hop interval.
    % For the averaged PSD (single composite estimate), the detection timestamp
    % is the center time of the signal, which corresponds to the midpoint of
    % the analyzed segment ensemble.
    %
    % Requirements: 6.3, 6.4, 6.6, 6.8

    threshold_dB = detection_config.threshold_dB;

    % Compute detection timestamp resolved to FFT hop interval.
    % The timestamp is the signal midpoint snapped to the nearest hop grid point.
    signal_midpoint = (time_vec(1) + time_vec(end)) / 2;
    hop_interval = hop / fs;  % hop interval in seconds
    % Snap midpoint to nearest hop grid (grid starts at time of first segment center)
    first_segment_center = time_vec(1) + (segment_length / 2) / fs;
    if hop_interval > 0
        num_hops_to_mid = round((signal_midpoint - first_segment_center) / hop_interval);
        detection_timestamp = first_segment_center + num_hops_to_mid * hop_interval;
    else
        detection_timestamp = signal_midpoint;
    end

    % Check if any band exceeds threshold
    detected = false;
    events = struct('timestamp', {}, 'band', {}, 'snr_dB', {}, 'peak_psd', {});

    for b = 1:num_bands
        if band_snr_dB(b) > threshold_dB
            detected = true;
            % Record detection event for this band
            evt.timestamp = detection_timestamp;
            evt.band = bands(b, :);  % [f_low, f_high]
            evt.snr_dB = band_snr_dB(b);
            evt.peak_psd = band_peak_psd(b);
            events(end + 1) = evt; %#ok<AGROW>
        end
    end

    %% 6. Assemble output struct
    detection_result.detected = detected;
    detection_result.events = events;
    detection_result.max_snr_dB = max_snr_dB;
    detection_result.max_snr_band = max_snr_band;
    detection_result.psd.values = psd_values;
    detection_result.psd.frequencies = frequencies;

end
