%% Test Suite: generate_earthquake
% Verifies earthquake source generation using Rayleigh-Wave-to-Acoustic Coupling
% Requirements: 1.6, 1.7, 1.8

function tests = test_generate_earthquake
    tests = functiontests(localfunctions);
end

%% Test: Basic valid generation
function test_basic_generation(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;  % 1 cm/s typical moderate earthquake
    cfg.duration = 60;

    waveform = generate_earthquake(cfg);

    % Verify output struct fields
    verifyTrue(testCase, isstruct(waveform));
    verifyTrue(testCase, isfield(waveform, 'pressure'));
    verifyTrue(testCase, isfield(waveform, 'time'));
    verifyTrue(testCase, isfield(waveform, 'sample_rate'));
    verifyTrue(testCase, isfield(waveform, 'source_type'));
    verifyTrue(testCase, isfield(waveform, 'params'));
    verifyTrue(testCase, isfield(waveform, 'metadata'));

    % Verify source type
    verifyEqual(testCase, waveform.source_type, 'earthquake');

    % Verify dimensions match
    verifyEqual(testCase, length(waveform.pressure), length(waveform.time));

    % Verify sample rate default
    verifyEqual(testCase, waveform.sample_rate, 100);
end

%% Test: Peak pressure matches coupling equation P = rho * c * v_z
function test_coupling_pressure(testCase)
    v_z = 0.05;  % 5 cm/s
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = v_z;
    cfg.duration = 120;

    waveform = generate_earthquake(cfg);

    % Expected peak: rho * c * v_z = 1.225 * 343 * 0.05 = 21.01 Pa
    expected_peak = 1.225 * 343 * v_z;
    actual_peak = max(abs(waveform.pressure));

    % Peak should match the coupling equation (within numerical tolerance)
    verifyEqual(testCase, actual_peak, expected_peak, 'RelTol', 0.01);
end

%% Test: Spectral content below 1 Hz (Requirement 1.6)
function test_spectral_content_below_1Hz(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;
    cfg.sample_rate = 100;
    cfg.duration = 200;  % Long duration for good freq resolution

    waveform = generate_earthquake(cfg);

    % Compute PSD
    N = length(waveform.pressure);
    freq = (0:N-1) * (waveform.sample_rate / N);
    P_fft = abs(fft(waveform.pressure)).^2 / N;

    % Only consider positive frequencies up to Nyquist
    half_N = floor(N/2);
    freq_pos = freq(1:half_N);
    psd_pos = P_fft(1:half_N);

    % Compute power below 1 Hz vs total power
    below_1Hz = freq_pos < 1.0;
    above_1Hz = freq_pos >= 1.0;

    power_below = sum(psd_pos(below_1Hz));
    power_above = sum(psd_pos(above_1Hz));
    total_power = power_below + power_above;

    % At least 95% of power should be below 1 Hz
    ratio = power_below / total_power;
    verifyGreaterThan(testCase, ratio, 0.95);
end

%% Test: Custom sample rate
function test_custom_sample_rate(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.02;
    cfg.sample_rate = 50;
    cfg.duration = 30;

    waveform = generate_earthquake(cfg);

    verifyEqual(testCase, waveform.sample_rate, 50);
    expected_samples = 30 * 50;
    verifyEqual(testCase, length(waveform.pressure), expected_samples);
end

%% Test: Amplitude scales with ground velocity (Requirement 1.8)
function test_amplitude_scaling(testCase)
    cfg1.type = 'earthquake';
    cfg1.params.vertical_ground_velocity = 0.01;
    cfg1.duration = 60;

    cfg2.type = 'earthquake';
    cfg2.params.vertical_ground_velocity = 0.1;  % 10x larger
    cfg2.duration = 60;

    waveform1 = generate_earthquake(cfg1);
    waveform2 = generate_earthquake(cfg2);

    peak1 = max(abs(waveform1.pressure));
    peak2 = max(abs(waveform2.pressure));

    % Peak should scale proportionally with velocity
    verifyEqual(testCase, peak2 / peak1, 10.0, 'RelTol', 0.01);
end

%% Test: Invalid input - not a struct
function test_invalid_input_not_struct(testCase)
    verifyError(testCase, @() generate_earthquake(42), ...
        'generate_earthquake:invalidInput');
end

%% Test: Invalid input - missing params
function test_missing_params(testCase)
    cfg.type = 'earthquake';
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:missingParams');
end

%% Test: Invalid input - missing velocity
function test_missing_velocity(testCase)
    cfg.type = 'earthquake';
    cfg.params.something_else = 1;
    cfg.duration = 10;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:missingVelocity');
end

%% Test: Invalid input - negative velocity
function test_negative_velocity(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = -0.01;
    cfg.duration = 10;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:invalidVelocity');
end

%% Test: Invalid input - zero velocity
function test_zero_velocity(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0;
    cfg.duration = 10;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:invalidVelocity');
end

%% Test: Invalid sample rate
function test_invalid_sample_rate_low(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;
    cfg.sample_rate = 5;  % Below minimum of 10
    cfg.duration = 10;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:invalidSampleRate');
end

%% Test: Invalid sample rate high
function test_invalid_sample_rate_high(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;
    cfg.sample_rate = 2000;  % Above maximum of 1000
    cfg.duration = 10;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:invalidSampleRate');
end

%% Test: Invalid duration
function test_invalid_duration(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;
    cfg.duration = -5;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:invalidDuration');
end

%% Test: Missing duration
function test_missing_duration(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;
    verifyError(testCase, @() generate_earthquake(cfg), ...
        'generate_earthquake:invalidDuration');
end

%% Test: Metadata contains expected fields
function test_metadata_fields(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.03;
    cfg.duration = 30;

    waveform = generate_earthquake(cfg);

    verifyEqual(testCase, waveform.metadata.model, 'Rayleigh-Wave-to-Acoustic Coupling');
    verifyEqual(testCase, waveform.metadata.vertical_ground_velocity_ms, 0.03);
    verifyEqual(testCase, waveform.metadata.air_density_kgm3, 1.225);
    verifyEqual(testCase, waveform.metadata.sound_speed_ms, 343);
    verifyEqual(testCase, waveform.metadata.lowpass_cutoff_Hz, 1.0);
    verifyEqual(testCase, waveform.metadata.units, 'SI (Pa, s, Hz)');
end

%% Test: Params are preserved in output
function test_params_preserved(testCase)
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.015;
    cfg.duration = 20;

    waveform = generate_earthquake(cfg);

    verifyEqual(testCase, waveform.params.vertical_ground_velocity, 0.015);
end
