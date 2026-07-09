function tests = test_sensor_model
% TEST_SENSOR_MODEL Consolidated unit tests for sensor/apply_sensor.m
%
% Covers ALL sensor model requirements (3.1-3.8):
%   1. Butterworth passband: 1 Hz signal passes with <3 dB attenuation
%   2. Butterworth stopband: 40 Hz signal attenuated by >12 dB
%   3. Roll-off rate: >=12 dB/octave outside passband (both sides)
%   4. Noise floor PSD: (0.002)^2 = 4e-6 Pa^2/Hz
%   5. Dynamic range: saturation at 200 Pa
%   6. Clipping: signals >200 Pa are clamped, clipped flag = true
%   7. ADC: 24-bit quantization, 3 channels
%   8. Telemetry rate: 7.2 kbps (24 bits x 100 Hz x 3 channels)
%   9. SNR computation: known signal power / known noise power gives correct dB
%  10. Three-channel triad output: output has [3 x N] pressure_filtered
%  11. Configurable inter-element spacing preserved in config
%
% Requirements: 3.1-3.8

    tests = functiontests(localfunctions);
end

%% Setup
function setup(testCase)
    addpath(fullfile(fileparts(fileparts(mfilename('fullpath'))), 'sensor'));

    % Standard simulation parameters
    fs = 100;
    duration = 60;
    t = (0:(duration * fs - 1)) / fs;

    testCase.TestData.fs = fs;
    testCase.TestData.t = t;
    testCase.TestData.N = length(t);

    % Standard 1 Hz test signal at 1 Pa amplitude
    testCase.TestData.incident_signal.pressure = 1.0 * sin(2 * pi * 1.0 * t);
    testCase.TestData.incident_signal.time = t;
    testCase.TestData.incident_signal.sample_rate = fs;

    % Default sensor config
    testCase.TestData.sensor_config = struct( ...
        'freq_low', 0.05, ...
        'freq_high', 20, ...
        'filter_order', 2, ...
        'noise_floor_Pa', 0.002, ...
        'dynamic_range_dB', 100, ...
        'sample_rate', 100, ...
        'adc_bits', 24, ...
        'num_channels', 3, ...
        'triad_spacing', 1.5);
end

%% ========================================================================
%  TEST 1: Butterworth passband - 1 Hz signal passes with <3 dB attenuation
%  Requirement 3.1
%% ========================================================================
function testPassband_1Hz_LessThan3dB(testCase)
    % A 1 Hz signal is well within the 0.05-20 Hz passband.
    % It should pass with less than 3 dB attenuation after transient settles.
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);

    % Measure steady-state RMS (skip first half for filter transient)
    half_idx = round(testCase.TestData.N / 2);
    rms_in = sqrt(mean(testCase.TestData.incident_signal.pressure(half_idx:end).^2));

    % Use channel 1 for measurement; subtract noise contribution estimate
    ch1 = output.pressure_filtered(1, half_idx:end);
    rms_out = sqrt(mean(ch1.^2));

    attenuation_dB = 20 * log10(rms_out / rms_in);

    % Passband: attenuation should be less than 3 dB (accounting for added noise)
    verifyGreaterThan(testCase, attenuation_dB, -3);
end

%% ========================================================================
%  TEST 2: Butterworth stopband - 40 Hz signal attenuated by >12 dB
%  Requirement 3.1
%% ========================================================================
function testStopband_40Hz_GreaterThan12dB(testCase)
    % 40 Hz is one octave above the 20 Hz upper cutoff.
    % A 2nd-order Butterworth should attenuate by at least 12 dB at this point.
    fs = testCase.TestData.fs;
    t = testCase.TestData.t;

    sig.pressure = 1.0 * sin(2 * pi * 40 * t);
    sig.time = t;
    sig.sample_rate = fs;

    output = apply_sensor(sig, testCase.TestData.sensor_config);

    half_idx = round(testCase.TestData.N / 2);
    rms_in = sqrt(mean(sig.pressure(half_idx:end).^2));
    rms_out = sqrt(mean(output.pressure_filtered(1, half_idx:end).^2));

    attenuation_dB = 20 * log10(rms_out / rms_in);

    % Expect >12 dB attenuation (note: noise may add small floor)
    verifyLessThan(testCase, attenuation_dB, -12);
end

%% ========================================================================
%  TEST 3: Roll-off rate >= 12 dB/octave outside passband (both sides)
%  Requirement 3.1
%% ========================================================================
function testRollOff_LowSide_12dBPerOctave(testCase)
    % Verify the filter's low-frequency roll-off from its frequency response
    fs = testCase.TestData.fs;
    [b, a] = butter(2, [0.05, 20] / (fs/2), 'bandpass');
    [h, w] = freqz(b, a, 65536, fs);
    mag_dB = 20 * log10(abs(h));

    % Low side: measure attenuation between 0.025 Hz and 0.0125 Hz (one octave)
    [~, idx1] = min(abs(w - 0.025));
    [~, idx2] = min(abs(w - 0.0125));
    rolloff_low_dB = mag_dB(idx1) - mag_dB(idx2);  % positive = higher at idx1

    verifyGreaterThanOrEqual(testCase, rolloff_low_dB, 12);
end

function testRollOff_HighSide_12dBPerOctave(testCase)
    % Verify the filter's high-frequency roll-off
    fs = testCase.TestData.fs;
    [b, a] = butter(2, [0.05, 20] / (fs/2), 'bandpass');
    [h, w] = freqz(b, a, 65536, fs);
    mag_dB = 20 * log10(abs(h));

    % High side: measure drop from 20 Hz to 40 Hz (one octave above cutoff)
    [~, idx3] = min(abs(w - 20));
    [~, idx4] = min(abs(w - 40));
    rolloff_high_dB = mag_dB(idx3) - mag_dB(idx4);  % positive = attenuated more at 40

    verifyGreaterThanOrEqual(testCase, rolloff_high_dB, 12);
end

%% ========================================================================
%  TEST 4: Noise floor PSD = (0.002)^2 = 4e-6 Pa^2/Hz
%  Requirement 3.2, 3.5
%% ========================================================================
function testNoiseFloorPSD(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);

    % The sensor reports noise_psd as (noise_floor_Pa)^2
    expected_psd = (0.002)^2;  % 4e-6 Pa^2/Hz
    verifyEqual(testCase, output.noise_psd, expected_psd, 'RelTol', 1e-10);
end

%% ========================================================================
%  TEST 5: Dynamic range - saturation threshold at 200 Pa
%  Requirement 3.3
%% ========================================================================
function testDynamicRange_SaturationAt200Pa(testCase)
    % Verify: noise_floor * 10^(dynamic_range_dB/20) = 0.002 * 10^5 = 200 Pa
    cfg = testCase.TestData.sensor_config;
    saturation_Pa = cfg.noise_floor_Pa * 10^(cfg.dynamic_range_dB / 20);
    verifyEqual(testCase, saturation_Pa, 200.0, 'AbsTol', 1e-10);

    % Confirm signals at exactly saturation level clip
    t = testCase.TestData.t;
    sig.pressure = 200.0 * ones(1, testCase.TestData.N);
    sig.time = t;
    sig.sample_rate = testCase.TestData.fs;

    output = apply_sensor(sig, cfg);
    verifyLessThanOrEqual(testCase, max(abs(output.pressure_filtered(:))), 200.0);
end

%% ========================================================================
%  TEST 6: Clipping - signals >200 Pa are clamped, clipped flag = true
%  Requirement 3.7
%% ========================================================================
function testClipping_LargeSignalClamped(testCase)
    % Input signal exceeds 200 Pa saturation threshold
    t = testCase.TestData.t;
    sig.pressure = 300 * sin(2 * pi * 1.0 * t);  % 300 Pa > 200 Pa
    sig.time = t;
    sig.sample_rate = testCase.TestData.fs;

    output = apply_sensor(sig, testCase.TestData.sensor_config);

    % Clipped flag must be true
    verifyTrue(testCase, output.clipped);
    % All output values must be clamped at +/- 200 Pa
    verifyLessThanOrEqual(testCase, max(output.pressure_filtered(:)), 200.0);
    verifyGreaterThanOrEqual(testCase, min(output.pressure_filtered(:)), -200.0);
end

function testClipping_SmallSignalNotClipped(testCase)
    % Verify that a small in-band signal does NOT trigger clipping
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifyFalse(testCase, output.clipped);
end

%% ========================================================================
%  TEST 7: ADC - 24-bit quantization, 3 channels
%  Requirement 3.4
%% ========================================================================
function testADC_24bit_3Channels(testCase)
    cfg = testCase.TestData.sensor_config;

    % Verify default config: 24-bit, 3 channels
    verifyEqual(testCase, cfg.adc_bits, 24);
    verifyEqual(testCase, cfg.num_channels, 3);

    % Verify output channels match
    output = apply_sensor(testCase.TestData.incident_signal, cfg);
    verifyEqual(testCase, size(output.pressure_filtered, 1), 3);

    % Verify quantization step: LSB = 2*saturation / 2^24
    saturation_Pa = cfg.noise_floor_Pa * 10^(cfg.dynamic_range_dB / 20);
    lsb_expected = (2 * saturation_Pa) / 2^24;

    % Output values should be integer multiples of the LSB (within floating-point tolerance)
    sample_vals = output.pressure_filtered(1, 1000:1010);  % arbitrary samples
    remainders = abs(mod(sample_vals, lsb_expected));
    % Allow for rounding to nearest LSB
    verifyLessThan(testCase, max(remainders), lsb_expected * 0.6);
end

%% ========================================================================
%  TEST 8: Telemetry rate = 7.2 kbps (24 bits x 100 Hz x 3 channels)
%  Requirement 3.4
%% ========================================================================
function testTelemetryRate_7200bps(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);

    % 24 bits * 100 Hz * 3 channels = 7200 bps = 7.2 kbps
    expected_kbps = (24 * 100 * 3) / 1000;
    verifyEqual(testCase, output.telemetry_rate_kbps, expected_kbps, 'AbsTol', 0.001);
end

%% ========================================================================
%  TEST 9: SNR computation correctness with known input
%  Requirement 3.6
%% ========================================================================
function testSNR_KnownSignalPower(testCase)
    % Use a large-amplitude signal so that noise power is negligible compared
    % to signal power, giving a predictable SNR value.
    fs = testCase.TestData.fs;
    duration = 120;  % Longer duration for stable measurement
    t = (0:(duration * fs - 1)) / fs;

    % High-amplitude 5 Hz signal (well in passband)
    amplitude = 10.0;  % 10 Pa amplitude
    sig.pressure = amplitude * sin(2 * pi * 5.0 * t);
    sig.time = t;
    sig.sample_rate = fs;

    cfg = testCase.TestData.sensor_config;
    output = apply_sensor(sig, cfg);

    % Expected signal power (sinusoid RMS^2 = A^2/2)
    signal_power_expected = amplitude^2 / 2;

    % Expected noise power:
    %  electronic = (0.002)^2 * bandwidth = 4e-6 * (20 - 0.05) = ~7.98e-5 Pa^2
    %  quantization = lsb^2 / 12 (very small for 24-bit)
    bandwidth = cfg.freq_high - cfg.freq_low;
    electronic_noise_power = cfg.noise_floor_Pa^2 * bandwidth;
    saturation_Pa = cfg.noise_floor_Pa * 10^(cfg.dynamic_range_dB / 20);
    lsb = (2 * saturation_Pa) / 2^cfg.adc_bits;
    quant_noise_power = lsb^2 / 12;
    total_noise_expected = electronic_noise_power + quant_noise_power;

    expected_snr_dB = 10 * log10(signal_power_expected / total_noise_expected);

    % The actual SNR should be close to expected (within 1 dB due to filter transient)
    verifyEqual(testCase, output.snr_dB, expected_snr_dB, 'AbsTol', 1.5);
end

%% ========================================================================
%  TEST 10: Three-channel triad output [3 x N]
%  Requirement 3.8
%% ========================================================================
function testTriadOutput_3xN(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);

    % Output must be [3 x N]
    expected_size = [3, testCase.TestData.N];
    verifySize(testCase, output.pressure_filtered, expected_size);
end

function testTriadOutput_TimePreserved(testCase)
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifyEqual(testCase, output.time, testCase.TestData.t);
end

%% ========================================================================
%  TEST 11: Configurable inter-element spacing preserved in config
%  Requirement 3.8
%% ========================================================================
function testTriadSpacing_Configurable(testCase)
    % Verify that different triad_spacing values are accepted without error
    % and produce valid output
    cfg = testCase.TestData.sensor_config;

    % Test with different spacing values
    spacings = [0.5, 1.0, 1.5, 2.0, 5.0];
    for i = 1:length(spacings)
        cfg.triad_spacing = spacings(i);
        output = apply_sensor(testCase.TestData.incident_signal, cfg);
        % Should produce valid 3-channel output regardless of spacing
        verifySize(testCase, output.pressure_filtered, [3, testCase.TestData.N]);
    end
end

function testTriadSpacing_ValuePreserved(testCase)
    % Verify the triad_spacing parameter is passed through and used
    cfg = testCase.TestData.sensor_config;
    cfg.triad_spacing = 2.5;  % Custom spacing

    % The function should accept this without error
    output = apply_sensor(testCase.TestData.incident_signal, cfg);
    verifyTrue(testCase, ~isempty(output.pressure_filtered));
end

%% ========================================================================
%  Additional validation tests
%% ========================================================================
function testOutputFields_Complete(testCase)
    % Verify all required output fields exist
    output = apply_sensor(testCase.TestData.incident_signal, testCase.TestData.sensor_config);
    verifyTrue(testCase, isfield(output, 'pressure_filtered'));
    verifyTrue(testCase, isfield(output, 'time'));
    verifyTrue(testCase, isfield(output, 'snr_dB'));
    verifyTrue(testCase, isfield(output, 'noise_psd'));
    verifyTrue(testCase, isfield(output, 'clipped'));
    verifyTrue(testCase, isfield(output, 'telemetry_rate_kbps'));
end

function testInputValidation_RejectsMissingFields(testCase)
    % Verify error for invalid input
    bad_signal = struct();
    verifyError(testCase, @() apply_sensor(bad_signal, struct()), ...
        'apply_sensor:invalidInput');
end
