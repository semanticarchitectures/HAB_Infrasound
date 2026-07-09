%% test_detection_pipeline.m - Unit tests for Detection Pipeline
% Tests for Task 7.3: Detection Pipeline (run_detection.m)
% Requirements: 6.1-6.8

function tests = test_detection_pipeline
    tests = functiontests(localfunctions);
end

%% Test 1: Strong signal detection - 1 Hz, 1 Pa signal with threshold 10 dB -> detected = true
function testStrongSignalDetection(testCase)
    % Generate a strong 1 Hz sinusoid at 1 Pa amplitude
    fs = 100;
    duration = 30;  % seconds, long enough for good spectral resolution
    t = (0:1/fs:(duration - 1/fs));

    % 1 Pa amplitude sinusoid at 1 Hz
    signal = 1.0 * sin(2 * pi * 1.0 * t);

    % Create sensor_output struct
    sensor_output.pressure_filtered = signal;  % single channel [1 x N]
    sensor_output.time = t;
    sensor_output.noise_psd = (0.002)^2;  % Pa^2/Hz (AMBA-1 noise floor)

    % Detection config: threshold 10 dB, band covering 1 Hz
    detection_config.threshold_dB = 10;
    detection_config.bands_of_interest = [0.5, 2.0];  % band containing 1 Hz
    detection_config.fft_window_length = 1024;
    detection_config.fft_overlap_pct = 50;

    result = run_detection(sensor_output, detection_config);

    % A 1 Pa signal against 0.002 Pa noise floor should easily exceed 10 dB
    verifyTrue(testCase, result.detected);
    verifyGreaterThan(testCase, result.max_snr_dB, 10);
end

%% Test 2: Weak signal non-detection - very small signal -> detected = false, max_snr_dB reported
function testWeakSignalNonDetection(testCase)
    % Generate a very weak signal (well below noise floor)
    fs = 100;
    duration = 30;
    t = (0:1/fs:(duration - 1/fs));

    % Extremely small signal: 1e-6 Pa (well below 0.002 Pa noise floor)
    signal = 1e-6 * sin(2 * pi * 1.0 * t);

    sensor_output.pressure_filtered = signal;
    sensor_output.time = t;
    sensor_output.noise_psd = (0.002)^2;  % Pa^2/Hz

    % Detection config with modest threshold
    detection_config.threshold_dB = 10;
    detection_config.bands_of_interest = [0.5, 2.0];
    detection_config.fft_window_length = 1024;
    detection_config.fft_overlap_pct = 50;

    result = run_detection(sensor_output, detection_config);

    % Signal is far below noise floor, should not detect
    verifyFalse(testCase, result.detected);
    % max_snr_dB should be reported (finite numeric value)
    verifyTrue(testCase, isfinite(result.max_snr_dB));
    % SNR should be below threshold
    verifyLessThan(testCase, result.max_snr_dB, detection_config.threshold_dB);
end

%% Test 3: PSD frequency resolution matches fs / fft_window_length
function testPSDFrequencyResolution(testCase)
    % Verify df = fs / fft_window_length
    fs = 100;
    duration = 30;
    t = (0:1/fs:(duration - 1/fs));

    signal = 0.1 * sin(2 * pi * 5.0 * t);

    sensor_output.pressure_filtered = signal;
    sensor_output.time = t;
    sensor_output.noise_psd = (0.002)^2;

    fft_window_length = 1024;
    detection_config.threshold_dB = 10;
    detection_config.bands_of_interest = [0.05, 20];
    detection_config.fft_window_length = fft_window_length;
    detection_config.fft_overlap_pct = 50;

    result = run_detection(sensor_output, detection_config);

    % Expected frequency resolution: 100 / 1024 ≈ 0.0977 Hz
    expected_df = fs / fft_window_length;
    % Compute actual df from returned frequency vector
    actual_df = result.psd.frequencies(2) - result.psd.frequencies(1);

    verifyEqual(testCase, actual_df, expected_df, 'AbsTol', 1e-10);
end

%% Test 4: Multi-band detection - detection in one band but not another
function testMultiBandDetection(testCase)
    % Generate signal at 1 Hz - should be detected in [0.5, 2] but not [5, 10]
    fs = 100;
    duration = 30;
    t = (0:1/fs:(duration - 1/fs));

    % Strong signal at 1 Hz
    signal = 0.5 * sin(2 * pi * 1.0 * t);

    sensor_output.pressure_filtered = signal;
    sensor_output.time = t;
    sensor_output.noise_psd = (0.002)^2;

    % Two bands: one containing signal, one without
    detection_config.threshold_dB = 10;
    detection_config.bands_of_interest = [0.5, 2.0; 5.0, 10.0];
    detection_config.fft_window_length = 1024;
    detection_config.fft_overlap_pct = 50;

    result = run_detection(sensor_output, detection_config);

    % Should detect because the first band has the signal
    verifyTrue(testCase, result.detected);

    % Check events: should have event in the [0.5, 2] band
    found_low_band = false;
    found_high_band = false;
    for i = 1:length(result.events)
        if result.events(i).band(1) == 0.5 && result.events(i).band(2) == 2.0
            found_low_band = true;
        end
        if result.events(i).band(1) == 5.0 && result.events(i).band(2) == 10.0
            found_high_band = true;
        end
    end

    % Signal at 1 Hz should trigger detection in [0.5, 2] band
    verifyTrue(testCase, found_low_band);
    % No signal at 5-10 Hz, should NOT trigger detection in that band
    verifyFalse(testCase, found_high_band);
end

%% Test 5: Event recording - verify .timestamp, .band, .snr_dB, .peak_psd fields
function testEventRecordingFields(testCase)
    % Generate a detectable signal to produce events
    fs = 100;
    duration = 30;
    t = (0:1/fs:(duration - 1/fs));

    signal = 1.0 * sin(2 * pi * 1.0 * t);

    sensor_output.pressure_filtered = signal;
    sensor_output.time = t;
    sensor_output.noise_psd = (0.002)^2;

    detection_config.threshold_dB = 5;
    detection_config.bands_of_interest = [0.5, 2.0];
    detection_config.fft_window_length = 1024;
    detection_config.fft_overlap_pct = 50;

    result = run_detection(sensor_output, detection_config);

    % Should be detected
    verifyTrue(testCase, result.detected);
    verifyGreaterThanOrEqual(testCase, length(result.events), 1);

    % Check that event has all required fields
    evt = result.events(1);
    verifyTrue(testCase, isfield(evt, 'timestamp'));
    verifyTrue(testCase, isfield(evt, 'band'));
    verifyTrue(testCase, isfield(evt, 'snr_dB'));
    verifyTrue(testCase, isfield(evt, 'peak_psd'));

    % Verify field types and values
    verifyTrue(testCase, isnumeric(evt.timestamp));
    verifyTrue(testCase, evt.timestamp >= t(1) && evt.timestamp <= t(end));
    verifyEqual(testCase, evt.band, [0.5, 2.0]);
    verifyTrue(testCase, evt.snr_dB > detection_config.threshold_dB);
    verifyTrue(testCase, evt.peak_psd > 0);
end

%% Test 6: Output struct - all required fields present
function testOutputStructFields(testCase)
    % Generate minimal valid inputs
    fs = 100;
    duration = 20;
    t = (0:1/fs:(duration - 1/fs));

    signal = 0.01 * randn(1, length(t));

    sensor_output.pressure_filtered = signal;
    sensor_output.time = t;
    sensor_output.noise_psd = (0.002)^2;

    detection_config.threshold_dB = 20;
    detection_config.bands_of_interest = [0.5, 5.0];
    detection_config.fft_window_length = 1024;
    detection_config.fft_overlap_pct = 50;

    result = run_detection(sensor_output, detection_config);

    % Verify all required output fields exist
    verifyTrue(testCase, isfield(result, 'detected'));
    verifyTrue(testCase, isfield(result, 'events'));
    verifyTrue(testCase, isfield(result, 'max_snr_dB'));
    verifyTrue(testCase, isfield(result, 'max_snr_band'));
    verifyTrue(testCase, isfield(result, 'psd'));

    % Verify PSD sub-struct fields
    verifyTrue(testCase, isfield(result.psd, 'values'));
    verifyTrue(testCase, isfield(result.psd, 'frequencies'));

    % Verify types
    verifyTrue(testCase, islogical(result.detected));
    verifyTrue(testCase, isstruct(result.events) || isempty(result.events));
    verifyTrue(testCase, isnumeric(result.max_snr_dB));
    verifyEqual(testCase, numel(result.max_snr_band), 2);
    verifyTrue(testCase, isnumeric(result.psd.values));
    verifyTrue(testCase, isnumeric(result.psd.frequencies));

    % Verify PSD frequency vector starts at 0 Hz
    verifyEqual(testCase, result.psd.frequencies(1), 0, 'AbsTol', 1e-10);

    % Verify max_snr_band is within configured bands
    verifyEqual(testCase, result.max_snr_band, [0.5, 5.0]);
end
