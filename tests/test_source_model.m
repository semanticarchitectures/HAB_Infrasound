%% test_source_model.m - Comprehensive integration tests for Source Model
% Tests the generate_source dispatcher and verifies physics across all 6 source types.
% Requirements: 1.1-1.9
%
% Tests:
%   1. Explosion: Friedlander shape (peak at t=0, exponential decay, negative phase)
%   2. Supersonic: N-wave duration inversely scales with Mach (M=2 vs M=4)
%   3. Rocket: Power concentration >= 90% in 0.5-2 Hz band
%   4. Microbarom: 3 dB bandwidth <= 0.1 Hz in 0.1-0.3 Hz band
%   5. Volcano tremor: Spectral content at Helmholtz resonant frequency
%   6. Earthquake: >95% spectral power below 1 Hz
%   7. Parameter validation: generate_source rejects invalid inputs
%   8. Output struct verification: all required fields present for each type

function tests = test_source_model
    tests = functiontests(localfunctions);
end

%% ========================================================================
%  1. EXPLOSION: Friedlander Shape Verification
% =========================================================================

function testExplosionFriedlanderShape(testCase)
% Verify explosion waveform has Friedlander shape:
%   - Peak overpressure at t=0
%   - Exponential decay during positive phase
%   - Negative phase undershoot (pressure goes below zero)
    cfg.type = 'explosion';
    cfg.params.yield_kg = 100;
    cfg.sample_rate = 1000;  % High sample rate for shape resolution

    waveform = generate_source(cfg);

    p = waveform.pressure;

    % Peak should be at or very near t=0 (first sample)
    [peak_val, peak_idx] = max(p);
    verifyEqual(testCase, peak_idx, 1, ...
        'AbsTol', 2, ... % Allow up to 2 samples tolerance
        'Peak overpressure should occur at or near t=0');
    verifyGreaterThan(testCase, peak_val, 0, ...
        'Peak overpressure must be positive');

    % Exponential decay: after the peak, pressure should be monotonically
    % decreasing toward zero before the negative phase crossover
    % Find zero-crossing in positive phase
    zero_crossings = find(diff(sign(p)) < 0);
    verifyNotEmpty(testCase, zero_crossings, ...
        'Waveform must cross zero (transition to negative phase)');

    first_zero_cross = zero_crossings(1);

    % Verify decay in first half of positive phase
    quarter_pos = round(first_zero_cross / 4);
    half_pos = round(first_zero_cross / 2);
    if quarter_pos > 1 && half_pos > quarter_pos
        verifyGreaterThan(testCase, p(quarter_pos), p(half_pos), ...
            'Pressure should decay during positive phase');
    end

    % Negative phase: minimum pressure must be below zero
    min_pressure = min(p);
    verifyLessThan(testCase, min_pressure, 0, ...
        'Friedlander waveform must have a negative phase undershoot');
end

%% ========================================================================
%  2. SUPERSONIC: N-wave Duration Inversely Scales with Mach
% =========================================================================

function testSupersonicDurationInverselyScalesWithMach(testCase)
% Verify that N-wave duration at M=2 is longer than at M=4
% T_N = 0.1 / sqrt(M^2 - 1), so higher Mach => shorter duration
    cfg_m2.type = 'supersonic';
    cfg_m2.params.mach = 2.0;
    cfg_m2.params.cross_section_area = 5.0;
    cfg_m2.sample_rate = 1000;
    cfg_m2.duration = 1.0;

    cfg_m4.type = 'supersonic';
    cfg_m4.params.mach = 4.0;
    cfg_m4.params.cross_section_area = 5.0;
    cfg_m4.sample_rate = 1000;
    cfg_m4.duration = 1.0;

    w_m2 = generate_source(cfg_m2);
    w_m4 = generate_source(cfg_m4);

    % Compute N-wave duration from metadata
    T_N_m2 = w_m2.metadata.n_wave_duration_s;
    T_N_m4 = w_m4.metadata.n_wave_duration_s;

    % M=2 duration should be longer than M=4
    verifyGreaterThan(testCase, T_N_m2, T_N_m4, ...
        'N-wave duration must be inversely related to Mach number');

    % Verify approximate ratio: T_N_m2/T_N_m4 ~ sqrt(M4^2-1)/sqrt(M2^2-1)
    expected_ratio = sqrt(4^2 - 1) / sqrt(2^2 - 1);
    actual_ratio = T_N_m2 / T_N_m4;
    verifyEqual(testCase, actual_ratio, expected_ratio, ...
        'RelTol', 0.01, ...
        'Duration ratio should match theory: sqrt(M4^2-1)/sqrt(M2^2-1)');
end

%% ========================================================================
%  3. ROCKET: Power Concentration >= 90% in 0.5-2 Hz Band
% =========================================================================

function testRocketPowerConcentration(testCase)
% Verify >= 90% of total acoustic power is in the 0.5-2 Hz band
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = 60;  % Long duration for spectral resolution

    waveform = generate_source(cfg);

    % Compute PSD
    N = length(waveform.pressure);
    fs = waveform.sample_rate;
    P_fft = fft(waveform.pressure);
    psd = (abs(P_fft(1:floor(N/2)+1)).^2) / (fs * N);
    psd(2:end-1) = 2 * psd(2:end-1);
    f = (0:floor(N/2)) * (fs / N);

    df = fs / N;
    total_power = sum(psd) * df;
    in_band = (f >= 0.5) & (f <= 2.0);
    in_band_power = sum(psd(in_band)) * df;

    power_ratio = in_band_power / total_power;

    verifyGreaterThanOrEqual(testCase, power_ratio, 0.90, ...
        sprintf('Rocket power in 0.5-2 Hz band: %.1f%% (need >= 90%%)', power_ratio*100));
end

%% ========================================================================
%  4. MICROBAROM: 3 dB Bandwidth <= 0.1 Hz in 0.1-0.3 Hz Band
% =========================================================================

function testMicrobaromBandwidth(testCase)
% Verify microbarom has 3 dB bandwidth <= 0.1 Hz within the 0.1-0.3 Hz band
    cfg.type = 'microbarom';
    cfg.params.wave_height = 3.0;     % meters
    cfg.params.wave_period = 10.0;    % seconds => f_acoustic = 0.2 Hz
    cfg.sample_rate = 100;
    cfg.duration = 600;  % 10 minutes for good spectral resolution

    waveform = generate_source(cfg);

    % Compute PSD
    N = length(waveform.pressure);
    fs = waveform.sample_rate;
    P_fft = fft(waveform.pressure);
    psd = (abs(P_fft(1:floor(N/2)+1)).^2) / (fs * N);
    psd(2:end-1) = 2 * psd(2:end-1);
    f = (0:floor(N/2)) * (fs / N);

    % Find peak in the 0.1-0.3 Hz band
    band_mask = (f >= 0.1) & (f <= 0.3);
    psd_band = psd;
    psd_band(~band_mask) = 0;
    [peak_power, peak_idx] = max(psd_band);

    % Find 3 dB bandwidth (half-power points)
    half_power = peak_power / 2;

    % Search for left -3 dB point
    left_idx = peak_idx;
    while left_idx > 1 && psd(left_idx) >= half_power
        left_idx = left_idx - 1;
    end

    % Search for right -3 dB point
    right_idx = peak_idx;
    while right_idx < length(psd) && psd(right_idx) >= half_power
        right_idx = right_idx + 1;
    end

    bandwidth_3dB = f(right_idx) - f(left_idx);

    verifyLessThanOrEqual(testCase, bandwidth_3dB, 0.1, ...
        sprintf('Microbarom 3 dB bandwidth: %.4f Hz (need <= 0.1 Hz)', bandwidth_3dB));
end

%% ========================================================================
%  5. VOLCANO TREMOR: Spectral Content at Helmholtz Resonant Frequency
% =========================================================================

function testVolcanoTremorHelmholtzResonance(testCase)
% Verify volcanic tremor has spectral content at the Helmholtz resonant frequency
    D = 50;  % Vent diameter (m)
    cfg.type = 'volcano';
    cfg.params.vent_diameter = D;
    cfg.params.eruption_rate = 1000;
    cfg.params.eruption_type = 'tremor';
    cfg.sample_rate = 100;
    cfg.duration = 60;

    waveform = generate_source(cfg);

    % Compute expected Helmholtz resonant frequency
    % f_res = (c_gas / (2*pi)) * sqrt(A / (V * L))
    c_gas = 400;
    A = pi * (D/2)^2;
    V = (4/3) * pi * D^3;
    L = D;
    f_res_expected = (c_gas / (2*pi)) * sqrt(A / (V * L));

    % Compute PSD of the waveform
    N = length(waveform.pressure);
    fs = waveform.sample_rate;
    P_fft = fft(waveform.pressure);
    psd = (abs(P_fft(1:floor(N/2)+1)).^2) / (fs * N);
    psd(2:end-1) = 2 * psd(2:end-1);
    f = (0:floor(N/2)) * (fs / N);

    % Find peak frequency
    [~, peak_idx] = max(psd);
    f_peak_actual = f(peak_idx);

    % Verify peak is near the expected Helmholtz frequency
    % Allow tolerance of +/- 20% or 0.5 Hz (whichever is larger)
    tol = max(0.2 * f_res_expected, 0.5);
    verifyEqual(testCase, f_peak_actual, f_res_expected, ...
        'AbsTol', tol, ...
        sprintf('Peak at %.2f Hz, expected Helmholtz resonance at %.2f Hz', ...
            f_peak_actual, f_res_expected));
end

%% ========================================================================
%  6. EARTHQUAKE: >95% Spectral Power Below 1 Hz
% =========================================================================

function testEarthquakeSpectralContentBelow1Hz(testCase)
% Verify that >95% of earthquake waveform power is below 1 Hz
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;  % m/s
    cfg.sample_rate = 100;
    cfg.duration = 120;  % 2 minutes for good low-freq resolution

    waveform = generate_source(cfg);

    % Compute PSD
    N = length(waveform.pressure);
    fs = waveform.sample_rate;
    P_fft = fft(waveform.pressure);
    psd = (abs(P_fft(1:floor(N/2)+1)).^2) / (fs * N);
    psd(2:end-1) = 2 * psd(2:end-1);
    f = (0:floor(N/2)) * (fs / N);

    df = fs / N;
    total_power = sum(psd) * df;
    below_1Hz = (f <= 1.0);
    power_below_1Hz = sum(psd(below_1Hz)) * df;

    power_ratio = power_below_1Hz / total_power;

    verifyGreaterThan(testCase, power_ratio, 0.95, ...
        sprintf('Earthquake power below 1 Hz: %.1f%% (need > 95%%)', power_ratio*100));
end

%% ========================================================================
%  7. PARAMETER VALIDATION: generate_source Rejects Invalid Inputs
% =========================================================================

function testRejectsInvalidType(testCase)
% generate_source should reject an unrecognized source type
    cfg.type = 'invalid_type';
    cfg.params.yield_kg = 100;
    cfg.duration = 5;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidType');
end

function testRejectsMissingType(testCase)
% generate_source should reject missing .type field
    cfg.params.yield_kg = 100;
    cfg.duration = 5;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:missingType');
end

function testRejectsNonStructInput(testCase)
% generate_source should reject non-struct input
    verifyError(testCase, @() generate_source('not_a_struct'), 'generate_source:invalidInput');
end

function testRejectsNegativeYield(testCase)
% generate_source should reject negative yield for explosion
    cfg.type = 'explosion';
    cfg.params.yield_kg = -10;
    cfg.duration = 5;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsMachLessThanOrEqualOne(testCase)
% generate_source should reject Mach <= 1.0 for supersonic
    cfg.type = 'supersonic';
    cfg.params.mach = 0.9;
    cfg.params.cross_section_area = 5.0;
    cfg.duration = 1;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsMachEqualOne(testCase)
% generate_source should reject Mach == 1.0 for supersonic
    cfg.type = 'supersonic';
    cfg.params.mach = 1.0;
    cfg.params.cross_section_area = 5.0;
    cfg.duration = 1;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsNegativeMassFlowRate(testCase)
% generate_source should reject negative mass flow rate for rocket
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = -100;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.duration = 10;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsNegativeWaveHeight(testCase)
% generate_source should reject negative wave height for microbarom
    cfg.type = 'microbarom';
    cfg.params.wave_height = -1;
    cfg.params.wave_period = 10;
    cfg.duration = 30;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsInvalidEruptionType(testCase)
% generate_source should reject invalid eruption_type for volcano
    cfg.type = 'volcano';
    cfg.params.vent_diameter = 50;
    cfg.params.eruption_rate = 1000;
    cfg.params.eruption_type = 'invalid';
    cfg.duration = 10;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsNegativeGroundVelocity(testCase)
% generate_source should reject negative vertical_ground_velocity
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = -0.01;
    cfg.duration = 30;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidParams');
end

function testRejectsInvalidSampleRate(testCase)
% generate_source should reject sample rate outside [10, 1000] Hz
    cfg.type = 'explosion';
    cfg.params.yield_kg = 100;
    cfg.sample_rate = 5000;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:invalidSampleRate');
end

function testRejectsMissingParams(testCase)
% generate_source should reject missing .params field
    cfg.type = 'explosion';
    cfg.duration = 5;

    verifyError(testCase, @() generate_source(cfg), 'generate_source:missingParams');
end

%% ========================================================================
%  8. OUTPUT STRUCT VERIFICATION: All Required Fields Present
% =========================================================================

function testExplosionOutputStructFields(testCase)
% Verify explosion output has all required fields
    cfg.type = 'explosion';
    cfg.params.yield_kg = 50;
    cfg.sample_rate = 100;

    waveform = generate_source(cfg);
    verifyOutputStruct(testCase, waveform, 'explosion');
end

function testSupersonicOutputStructFields(testCase)
% Verify supersonic output has all required fields
    cfg.type = 'supersonic';
    cfg.params.mach = 2.5;
    cfg.params.cross_section_area = 3.0;
    cfg.sample_rate = 100;
    cfg.duration = 1.0;

    waveform = generate_source(cfg);
    verifyOutputStruct(testCase, waveform, 'supersonic');
end

function testRocketOutputStructFields(testCase)
% Verify rocket output has all required fields
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = 10;

    waveform = generate_source(cfg);
    verifyOutputStruct(testCase, waveform, 'rocket');
end

function testMicrobaromOutputStructFields(testCase)
% Verify microbarom output has all required fields
    cfg.type = 'microbarom';
    cfg.params.wave_height = 3.0;
    cfg.params.wave_period = 10.0;
    cfg.sample_rate = 100;
    cfg.duration = 60;

    waveform = generate_source(cfg);
    verifyOutputStruct(testCase, waveform, 'microbarom');
end

function testVolcanoOutputStructFields(testCase)
% Verify volcano output has all required fields
    cfg.type = 'volcano';
    cfg.params.vent_diameter = 50;
    cfg.params.eruption_rate = 1000;
    cfg.params.eruption_type = 'tremor';
    cfg.sample_rate = 100;
    cfg.duration = 30;

    waveform = generate_source(cfg);
    verifyOutputStruct(testCase, waveform, 'volcano');
end

function testEarthquakeOutputStructFields(testCase)
% Verify earthquake output has all required fields
    cfg.type = 'earthquake';
    cfg.params.vertical_ground_velocity = 0.01;
    cfg.sample_rate = 100;
    cfg.duration = 60;

    waveform = generate_source(cfg);
    verifyOutputStruct(testCase, waveform, 'earthquake');
end

%% ========================================================================
%  HELPER FUNCTIONS
% =========================================================================

function verifyOutputStruct(testCase, waveform, expected_type)
% Helper: verify all required output struct fields are present and valid
    required_fields = {'pressure', 'time', 'sample_rate', 'source_type', 'params', 'metadata'};
    for i = 1:length(required_fields)
        verifyTrue(testCase, isfield(waveform, required_fields{i}), ...
            sprintf('Missing required field: .%s', required_fields{i}));
    end

    % Verify types
    verifyTrue(testCase, isnumeric(waveform.pressure), 'pressure must be numeric');
    verifyTrue(testCase, isnumeric(waveform.time), 'time must be numeric');
    verifyTrue(testCase, isnumeric(waveform.sample_rate), 'sample_rate must be numeric');
    verifyTrue(testCase, isscalar(waveform.sample_rate), 'sample_rate must be scalar');
    verifyTrue(testCase, isstruct(waveform.params), 'params must be struct');
    verifyTrue(testCase, isstruct(waveform.metadata), 'metadata must be struct');

    % Verify source type matches
    verifyEqual(testCase, waveform.source_type, expected_type);

    % Verify pressure and time have matching lengths
    verifyEqual(testCase, length(waveform.pressure), length(waveform.time), ...
        'pressure and time must have the same length');

    % Verify non-empty
    verifyGreaterThan(testCase, length(waveform.pressure), 0, ...
        'pressure array must be non-empty');

    % Verify sample rate is in valid range
    verifyGreaterThanOrEqual(testCase, waveform.sample_rate, 10);
    verifyLessThanOrEqual(testCase, waveform.sample_rate, 1000);
end
