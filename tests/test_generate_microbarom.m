function tests = test_generate_microbarom
% TEST_GENERATE_MICROBAROM Unit tests for microbarom source generation.
%   Tests verify compliance with Requirements 1.4, 1.7, and 1.8:
%   - Narrowband signal in 0.1-0.3 Hz band using Longuet-Higgins theory
%   - 3 dB bandwidth <= 0.1 Hz
%   - Explicit sample rate metadata, SI units
%   - Parameterized by physical scaling variables (wave_height, wave_period)

    tests = functiontests(localfunctions);
end

%% Test: Valid microbarom generation with typical ocean wave parameters
function testValidGeneration(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 3.0;    % 3 meter significant wave height
    cfg.params.wave_period = 10.0;   % 10 second peak wave period
    cfg.duration = 100;
    cfg.sample_rate = 100;

    waveform = generate_microbarom(cfg);

    % Verify output struct fields exist
    verifyTrue(testCase, isfield(waveform, 'pressure'));
    verifyTrue(testCase, isfield(waveform, 'time'));
    verifyTrue(testCase, isfield(waveform, 'sample_rate'));
    verifyTrue(testCase, isfield(waveform, 'source_type'));
    verifyTrue(testCase, isfield(waveform, 'params'));
    verifyTrue(testCase, isfield(waveform, 'metadata'));

    % Verify source type
    verifyEqual(testCase, waveform.source_type, 'microbarom');

    % Verify sample rate stored correctly
    verifyEqual(testCase, waveform.sample_rate, 100);

    % Verify time vector length matches pressure
    verifyEqual(testCase, length(waveform.time), length(waveform.pressure));

    % Verify params copied for traceability
    verifyEqual(testCase, waveform.params.wave_height, 3.0);
    verifyEqual(testCase, waveform.params.wave_period, 10.0);
end

%% Test: Acoustic frequency is 2/wave_period (Longuet-Higgins doubling)
function testAcousticFrequencyDoubling(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 10.0;  % f_ocean = 0.1 Hz, f_acoustic = 0.2 Hz
    cfg.duration = 200;
    cfg.sample_rate = 100;

    waveform = generate_microbarom(cfg);

    % Verify metadata records acoustic frequency correctly
    expected_f = 2.0 / 10.0;  % 0.2 Hz
    verifyEqual(testCase, waveform.metadata.acoustic_frequency_Hz, expected_f, 'AbsTol', 1e-10);

    % Verify via PSD that peak power is near 0.2 Hz
    N = length(waveform.pressure);
    f = (0:N-1) * (cfg.sample_rate / N);
    P = abs(fft(waveform.pressure)).^2 / N;
    P_half = P(1:floor(N/2)+1);
    f_half = f(1:floor(N/2)+1);

    [~, idx_peak] = max(P_half);
    f_peak = f_half(idx_peak);
    verifyEqual(testCase, f_peak, 0.2, 'AbsTol', 0.02);
end

%% Test: Signal is in the 0.1-0.3 Hz microbarom band
function testFrequencyInMicrobaromBand(testCase)
    % Test at band edges
    % f_acoustic = 0.1 Hz requires wave_period = 20 s
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 20.0;  % f_acoustic = 0.1 Hz (lower edge)
    cfg.duration = 200;
    cfg.sample_rate = 100;

    waveform = generate_microbarom(cfg);
    verifyEqual(testCase, waveform.metadata.acoustic_frequency_Hz, 0.1, 'AbsTol', 1e-10);

    % f_acoustic = 0.3 Hz requires wave_period = 2/0.3 = 6.667 s
    cfg.params.wave_period = 2.0 / 0.3;  % f_acoustic = 0.3 Hz (upper edge)
    waveform = generate_microbarom(cfg);
    verifyEqual(testCase, waveform.metadata.acoustic_frequency_Hz, 0.3, 'AbsTol', 1e-10);
end

%% Test: 3 dB bandwidth is <= 0.1 Hz (narrowband requirement)
function testBandwidthConstraint(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 3.0;
    cfg.params.wave_period = 10.0;  % f_acoustic = 0.2 Hz
    cfg.duration = 500;             % Long duration for spectral resolution
    cfg.sample_rate = 100;

    waveform = generate_microbarom(cfg);

    % Compute PSD
    N = length(waveform.pressure);
    f = (0:N-1) * (cfg.sample_rate / N);
    P = abs(fft(waveform.pressure)).^2 / N;
    P_half = P(1:floor(N/2)+1);
    f_half = f(1:floor(N/2)+1);

    % Find peak
    [P_max, idx_peak] = max(P_half);

    % Find 3 dB points (half-power = P_max / 2)
    P_3dB = P_max / 2;

    % Search left of peak for lower 3 dB point
    idx_lower = find(P_half(1:idx_peak) < P_3dB, 1, 'last');
    if isempty(idx_lower)
        idx_lower = 1;
    end

    % Search right of peak for upper 3 dB point
    idx_upper = idx_peak + find(P_half(idx_peak:end) < P_3dB, 1, 'first') - 1;
    if isempty(idx_upper)
        idx_upper = length(f_half);
    end

    bandwidth_3dB = f_half(idx_upper) - f_half(idx_lower);
    verifyLessThanOrEqual(testCase, bandwidth_3dB, 0.1);
end

%% Test: Pressure amplitude scales with wave height squared
function testAmplitudeScalesWithHeightSquared(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_period = 10.0;
    cfg.duration = 100;
    cfg.sample_rate = 100;

    % Generate with H = 2 m
    cfg.params.wave_height = 2.0;
    waveform1 = generate_microbarom(cfg);

    % Generate with H = 4 m (double height)
    cfg.params.wave_height = 4.0;
    waveform2 = generate_microbarom(cfg);

    % Peak amplitude should scale as H^2: (4/2)^2 = 4x
    amp_ratio = waveform2.metadata.peak_pressure_amplitude_Pa / ...
                waveform1.metadata.peak_pressure_amplitude_Pa;
    verifyEqual(testCase, amp_ratio, 4.0, 'AbsTol', 1e-10);
end

%% Test: Changing wave_period produces different waveform (Req 1.8)
function testParameterChangesOutput(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.duration = 100;
    cfg.sample_rate = 100;

    cfg.params.wave_period = 10.0;
    waveform1 = generate_microbarom(cfg);

    cfg.params.wave_period = 8.0;
    waveform2 = generate_microbarom(cfg);

    % Acoustic frequencies should differ
    verifyNotEqual(testCase, waveform1.metadata.acoustic_frequency_Hz, ...
                             waveform2.metadata.acoustic_frequency_Hz);
end

%% Test: Default sample rate is 100 Hz when not specified
function testDefaultSampleRate(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 10.0;
    cfg.duration = 50;

    waveform = generate_microbarom(cfg);
    verifyEqual(testCase, waveform.sample_rate, 100);
end

%% Test: Custom sample rate is respected
function testCustomSampleRate(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 10.0;
    cfg.duration = 50;
    cfg.sample_rate = 50;

    waveform = generate_microbarom(cfg);
    verifyEqual(testCase, waveform.sample_rate, 50);

    % Verify time vector spacing matches
    dt = waveform.time(2) - waveform.time(1);
    verifyEqual(testCase, dt, 1/50, 'AbsTol', 1e-12);
end

%% Test: Invalid inputs rejected with appropriate error IDs
function testInvalidInputNotStruct(testCase)
    verifyError(testCase, @() generate_microbarom('not_a_struct'), ...
        'generate_microbarom:invalidInput');
end

function testInvalidMissingParams(testCase)
    cfg.type = 'microbarom';
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:missingParams');
end

function testInvalidMissingWaveHeight(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_period = 10.0;
    cfg.duration = 50;
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:missingWaveHeight');
end

function testInvalidNegativeWaveHeight(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = -1.0;
    cfg.params.wave_period = 10.0;
    cfg.duration = 50;
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:invalidWaveHeight');
end

function testInvalidMissingWavePeriod(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.duration = 50;
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:missingWavePeriod');
end

function testInvalidNegativeWavePeriod(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = -5.0;
    cfg.duration = 50;
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:invalidWavePeriod');
end

function testInvalidFrequencyOutOfBand(testCase)
    % wave_period = 3 s => f_acoustic = 2/3 = 0.667 Hz (above 0.3 Hz)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 3.0;
    cfg.duration = 50;
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:invalidFrequency');
end

function testInvalidSampleRate(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 10.0;
    cfg.duration = 50;
    cfg.sample_rate = 5;  % Below minimum 10 Hz
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:invalidSampleRate');
end

function testInvalidDuration(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 2.0;
    cfg.params.wave_period = 10.0;
    cfg.duration = -10;
    verifyError(testCase, @() generate_microbarom(cfg), ...
        'generate_microbarom:invalidDuration');
end

%% Test: Metadata contains expected fields
function testMetadataFields(testCase)
    cfg.type = 'microbarom';
    cfg.params.wave_height = 3.0;
    cfg.params.wave_period = 10.0;
    cfg.duration = 50;

    waveform = generate_microbarom(cfg);

    verifyTrue(testCase, isfield(waveform.metadata, 'generation_time'));
    verifyTrue(testCase, isfield(waveform.metadata, 'model_version'));
    verifyTrue(testCase, isfield(waveform.metadata, 'acoustic_frequency_Hz'));
    verifyTrue(testCase, isfield(waveform.metadata, 'ocean_wavelength_m'));
    verifyTrue(testCase, isfield(waveform.metadata, 'peak_pressure_amplitude_Pa'));
    verifyTrue(testCase, isfield(waveform.metadata, 'target_bandwidth_Hz'));
    verifyEqual(testCase, waveform.metadata.model_version, 'Longuet-Higgins-v1.0');
end
