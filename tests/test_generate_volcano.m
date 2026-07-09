%% Test Suite for generate_volcano
% Validates the volcanic eruption source model (Helmholtz Resonator for tremor
% and Acoustic Monopole-Dipole for explosive events).
% Validates: Requirements 1.5, 1.7, 1.8

function tests = test_generate_volcano
    tests = functiontests(localfunctions);
end

%% ========== TREMOR MODE TESTS ==========

function test_tremor_basic_output(testCase)
% Test basic tremor waveform generation produces valid output struct
    cfg = make_config('tremor', 10, 500, 100, 60);
    wf = generate_volcano(cfg);

    verifyEqual(testCase, wf.source_type, 'volcano');
    verifyEqual(testCase, wf.sample_rate, 100);
    verifyEqual(testCase, size(wf.pressure, 1), 1);  % Row vector
    verifyEqual(testCase, length(wf.pressure), length(wf.time));
    verifyEqual(testCase, wf.params.vent_diameter, 10);
    verifyEqual(testCase, wf.params.eruption_rate, 500);
    verifyEqual(testCase, wf.params.eruption_type, 'tremor');
    verifyTrue(testCase, isstruct(wf.metadata));
    verifyEqual(testCase, wf.metadata.model, 'Helmholtz Resonator');
end

function test_tremor_helmholtz_frequency(testCase)
% Verify that the tremor signal has spectral content at the Helmholtz
% resonant frequency: f = (c / (2*pi)) * sqrt(A / (V * L))
    D = 10;  % vent diameter
    cfg = make_config('tremor', D, 1000, 100, 120);
    wf = generate_volcano(cfg);

    % Compute expected resonant frequency
    c_gas = 400;
    A = pi * (D/2)^2;
    V = (4/3) * pi * D^3;
    L = D;
    f_expected = (c_gas / (2*pi)) * sqrt(A / (V * L));

    % Find peak frequency in the PSD
    N = length(wf.pressure);
    f_vec = (0:N-1) * (wf.sample_rate / N);
    P = abs(fft(wf.pressure)).^2 / N;
    P_half = P(1:floor(N/2));
    f_half = f_vec(1:floor(N/2));

    % Find the dominant frequency (exclude DC)
    [~, idx] = max(P_half(2:end));
    f_peak = f_half(idx + 1);

    % The peak frequency should be close to the Helmholtz prediction
    % Allow 20% tolerance due to normalization and harmonic content
    verifyLessThan(testCase, abs(f_peak - f_expected) / f_expected, 0.20);
end

function test_tremor_amplitude_scales_with_eruption_rate(testCase)
% Verify that tremor amplitude increases with eruption rate
    cfg1 = make_config('tremor', 10, 100, 100, 30);
    cfg2 = make_config('tremor', 10, 1000, 100, 30);

    wf1 = generate_volcano(cfg1);
    wf2 = generate_volcano(cfg2);

    rms1 = rms(wf1.pressure);
    rms2 = rms(wf2.pressure);

    verifyGreaterThan(testCase, rms2, rms1);
end

%% ========== EXPLOSIVE MODE TESTS ==========

function test_explosive_basic_output(testCase)
% Test basic explosive waveform generation
    cfg = make_config('explosive', 15, 2000, 100, 60);
    wf = generate_volcano(cfg);

    verifyEqual(testCase, wf.source_type, 'volcano');
    verifyEqual(testCase, wf.sample_rate, 100);
    verifyEqual(testCase, size(wf.pressure, 1), 1);  % Row vector
    verifyEqual(testCase, length(wf.pressure), length(wf.time));
    verifyEqual(testCase, wf.metadata.model, 'Acoustic Monopole-Dipole');
end

function test_explosive_monopole_scaling(testCase)
% Verify monopole pressure scales linearly with eruption rate
% P_monopole = rho * Q / (4*pi*r)
    cfg1 = make_config('explosive', 10, 500, 100, 60);
    cfg2 = make_config('explosive', 10, 1000, 100, 60);

    wf1 = generate_volcano(cfg1);
    wf2 = generate_volcano(cfg2);

    peak1 = max(abs(wf1.pressure));
    peak2 = max(abs(wf2.pressure));

    % Doubling eruption rate should approximately double peak pressure
    ratio = peak2 / peak1;
    verifyGreaterThan(testCase, ratio, 1.5);
    verifyLessThan(testCase, ratio, 2.5);
end

function test_explosive_impulsive_character(testCase)
% Verify the explosive mode produces impulsive (non-continuous) waveform
    cfg = make_config('explosive', 10, 1000, 100, 60);
    wf = generate_volcano(cfg);

    % The waveform should decay: energy in second half < energy in first half
    mid = floor(length(wf.pressure) / 2);
    energy_first = sum(wf.pressure(1:mid).^2);
    energy_second = sum(wf.pressure(mid+1:end).^2);

    verifyGreaterThan(testCase, energy_first, energy_second);
end

%% ========== SAMPLE RATE AND DURATION TESTS ==========

function test_default_sample_rate(testCase)
% Test that default sample rate is 100 Hz
    cfg = struct('type', 'volcano', 'duration', 10, ...
        'params', struct('vent_diameter', 10, 'eruption_rate', 500, ...
                         'eruption_type', 'tremor'));
    wf = generate_volcano(cfg);
    verifyEqual(testCase, wf.sample_rate, 100);
end

function test_custom_sample_rate(testCase)
% Test custom sample rate
    cfg = make_config('tremor', 10, 500, 250, 10);
    wf = generate_volcano(cfg);
    verifyEqual(testCase, wf.sample_rate, 250);
    expected_N = 250 * 10;
    verifyEqual(testCase, length(wf.pressure), expected_N);
end

function test_time_vector_correct(testCase)
% Verify time vector properties
    cfg = make_config('explosive', 10, 1000, 100, 5);
    wf = generate_volcano(cfg);

    verifyEqual(testCase, wf.time(1), 0);
    dt = 1/100;
    verifyEqual(testCase, wf.time(2) - wf.time(1), dt, 'AbsTol', 1e-12);
    verifyLessThanOrEqual(testCase, wf.time(end), 5);
end

%% ========== VALIDATION / ERROR HANDLING TESTS ==========

function test_error_missing_vent_diameter(testCase)
    cfg = struct('type', 'volcano', 'duration', 10, ...
        'params', struct('eruption_rate', 500, 'eruption_type', 'tremor'));
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:missingVentDiameter');
end

function test_error_invalid_vent_diameter(testCase)
    cfg = make_config('tremor', -5, 500, 100, 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidVentDiameter');
end

function test_error_zero_vent_diameter(testCase)
    cfg = make_config('tremor', 0, 500, 100, 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidVentDiameter');
end

function test_error_missing_eruption_rate(testCase)
    cfg = struct('type', 'volcano', 'duration', 10, ...
        'params', struct('vent_diameter', 10, 'eruption_type', 'tremor'));
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:missingEruptionRate');
end

function test_error_invalid_eruption_rate(testCase)
    cfg = make_config('tremor', 10, -100, 100, 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidEruptionRate');
end

function test_error_invalid_eruption_type(testCase)
    cfg = make_config('invalid', 10, 500, 100, 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidEruptionType');
end

function test_error_missing_eruption_type(testCase)
    cfg = struct('type', 'volcano', 'duration', 10, ...
        'params', struct('vent_diameter', 10, 'eruption_rate', 500));
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:missingEruptionType');
end

function test_error_sample_rate_too_low(testCase)
    cfg = make_config('tremor', 10, 500, 5, 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidSampleRate');
end

function test_error_sample_rate_too_high(testCase)
    cfg = make_config('tremor', 10, 500, 1500, 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidSampleRate');
end

function test_error_missing_duration(testCase)
    cfg = struct('type', 'volcano', 'sample_rate', 100, ...
        'params', struct('vent_diameter', 10, 'eruption_rate', 500, ...
                         'eruption_type', 'tremor'));
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:missingDuration');
end

function test_error_invalid_duration(testCase)
    cfg = make_config('tremor', 10, 500, 100, -5);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:invalidDuration');
end

function test_error_not_struct(testCase)
    verifyError(testCase, @() generate_volcano(42), 'generate_volcano:invalidInput');
end

function test_error_missing_params(testCase)
    cfg = struct('type', 'volcano', 'duration', 10);
    verifyError(testCase, @() generate_volcano(cfg), 'generate_volcano:missingParams');
end

%% ========== REQUIREMENT 1.8 - PARAMETERIZATION ==========

function test_different_vent_diameters_produce_different_waveforms(testCase)
% Req 1.8: changing input parameters produces correspondingly different output
    cfg1 = make_config('tremor', 5, 500, 100, 30);
    cfg2 = make_config('tremor', 20, 500, 100, 30);

    wf1 = generate_volcano(cfg1);
    wf2 = generate_volcano(cfg2);

    % Waveforms should differ
    verifyGreaterThan(testCase, max(abs(wf1.pressure - wf2.pressure)), 0);
end

%% ========== HELPER FUNCTIONS ==========

function cfg = make_config(eruption_type, vent_diameter, eruption_rate, sample_rate, duration)
    cfg.type = 'volcano';
    cfg.params.vent_diameter = vent_diameter;
    cfg.params.eruption_rate = eruption_rate;
    cfg.params.eruption_type = eruption_type;
    cfg.sample_rate = sample_rate;
    cfg.duration = duration;
end
