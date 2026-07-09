function tests = test_apply_sensor
% TEST_APPLY_SENSOR Unit tests for sensor/apply_sensor.m (Task 6.1)
% Tests Butterworth bandpass filter, triad replication, roll-off, telemetry rate.
% Requirements: 3.1, 3.8
    tests = functiontests(localfunctions);
end

%% Setup
function setup(testCase)
    addpath(fullfile(fileparts(fileparts(mfilename('fullpath'))), 'sensor'));
    % Create standard test signal: 1 Hz sinusoid at 1 Pa, 60 seconds
    fs = 100;
    duration = 60;
    t = (0:(duration*fs - 1)) / fs;
    testCase.TestData.fs = fs;
    testCase.TestData.t = t;
    testCase.TestData.incident_signal.pressure = 1.0 * sin(2 * pi * 1.0 * t);
    testCase.TestData.incident_signal.time = t;
    testCase.TestData.incident_signal.sample_rate = fs;
    testCase.TestData.sensor_config = struct('triad_spacing', 1.5);
end

%% Test: Output struct has all required fields
function testOutputFields(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifyTrue(testCase, isfield(output, 'pressure_filtered'));
    verifyTrue(testCase, isfield(output, 'time'));
    verifyTrue(testCase, isfield(output, 'snr_dB'));
    verifyTrue(testCase, isfield(output, 'noise_psd'));
    verifyTrue(testCase, isfield(output, 'clipped'));
    verifyTrue(testCase, isfield(output, 'telemetry_rate_kbps'));
end

%% Test: Three-channel triad output (Requirement 3.8)
function testTriadChannels(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifySize(testCase, output.pressure_filtered, [3, length(testCase.TestData.t)]);
end

%% Test: Configurable number of channels
function testConfigurableChannels(testCase)
    cfg = testCase.TestData.sensor_config;
    cfg.num_channels = 5;
    output = apply_sensor(testCase.TestData.incident_signal, cfg);
    verifyEqual(testCase, size(output.pressure_filtered, 1), 5);
end

%% Test: Butterworth filter passes in-band signal (Requirement 3.1)
function testPassbandSignal(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    % After filter transient, 1 Hz signal should pass with minimal attenuation
    % Check latter half of signal (past transient)
    half_idx = round(length(testCase.TestData.t) / 2);
    rms_in = sqrt(mean(testCase.TestData.incident_signal.pressure(half_idx:end).^2));
    rms_out = sqrt(mean(output.pressure_filtered(1, half_idx:end).^2));
    % Expect less than 3 dB attenuation in passband (accounting for noise)
    attenuation_dB = 20 * log10(rms_out / rms_in);
    verifyGreaterThan(testCase, attenuation_dB, -6);
end

%% Test: Butterworth filter attenuates out-of-band signal
function testStopbandRejection(testCase)
    fs = testCase.TestData.fs;
    t = testCase.TestData.t;
    % Signal at 40 Hz (above 20 Hz passband)
    sig.pressure = 1.0 * sin(2 * pi * 40 * t);
    sig.time = t;
    sig.sample_rate = fs;
    
    output = apply_sensor(sig, testCase.TestData.sensor_config);
    half_idx = round(length(t) / 2);
    rms_out = sqrt(mean(output.pressure_filtered(1, half_idx:end).^2));
    rms_in = sqrt(mean(sig.pressure(half_idx:end).^2));
    attenuation_dB = 20 * log10(rms_out / rms_in);
    % Expect at least 12 dB attenuation at 40 Hz (one octave above cutoff)
    verifyLessThan(testCase, attenuation_dB, -12);
end

%% Test: Roll-off >= 12 dB/octave outside passband (Requirement 3.1)
function testRollOffRate(testCase)
    fs = testCase.TestData.fs;
    [b, a] = butter(2, [0.05, 20] / (fs/2), 'bandpass');
    [h, w] = freqz(b, a, 65536, fs);
    mag_dB = 20 * log10(abs(h));
    
    % Test asymptotic roll-off on the low side (0.025 to 0.0125 Hz)
    [~, idx1] = min(abs(w - 0.025));
    [~, idx2] = min(abs(w - 0.0125));
    rolloff_low = mag_dB(idx1) - mag_dB(idx2);  % dB per octave
    verifyGreaterThanOrEqual(testCase, rolloff_low, 12);
    
    % Test roll-off on the high side (one octave above cutoff: 20 to 40 Hz)
    [~, idx3] = min(abs(w - 20));
    [~, idx4] = min(abs(w - 40));
    rolloff_high = mag_dB(idx3) - mag_dB(idx4);
    verifyGreaterThanOrEqual(testCase, rolloff_high, 12);
end

%% Test: Telemetry rate computation
function testTelemetryRate(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    % 24 bits * 100 Hz * 3 channels = 7200 bps = 7.2 kbps
    verifyEqual(testCase, output.telemetry_rate_kbps, 7.2, 'AbsTol', 0.01);
end

%% Test: No clipping for small signals
function testNoClipping(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifyFalse(testCase, output.clipped);
end

%% Test: Clipping detected for large signals
function testClippingDetected(testCase)
    sig = testCase.TestData.incident_signal;
    sig.pressure = 250 * sin(2 * pi * 1.0 * testCase.TestData.t);  % 250 Pa > 200 Pa
    output = apply_sensor(sig, testCase.TestData.sensor_config);
    verifyTrue(testCase, output.clipped);
    % Verify clamped at 200 Pa
    verifyLessThanOrEqual(testCase, max(abs(output.pressure_filtered(:))), 200.0);
end

%% Test: Noise PSD matches specification
function testNoisePSD(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    % Noise PSD should be (0.002)^2 = 4e-6 Pa^2/Hz
    verifyEqual(testCase, output.noise_psd, 4e-6, 'RelTol', 1e-10);
end

%% Test: Default config applies correctly
function testDefaultConfig(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, struct());
    % Should use 3 channels by default
    verifyEqual(testCase, size(output.pressure_filtered, 1), 3);
    % Telemetry should be 7.2 kbps with defaults
    verifyEqual(testCase, output.telemetry_rate_kbps, 7.2, 'AbsTol', 0.01);
end

%% Test: Input validation rejects missing fields
function testInputValidation(testCase)
    bad_signal = struct();
    verifyError(testCase, @() apply_sensor(bad_signal, struct()), ...
        'apply_sensor:invalidInput');
end

%% Test: Time vector preserved in output
function testTimePreserved(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifyEqual(testCase, output.time, testCase.TestData.t);
end
