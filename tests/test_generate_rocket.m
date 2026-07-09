%% test_generate_rocket.m - Unit tests for generate_rocket source model
% Tests for Task 2.3: Rocket launch source using Eldred's Distributed Source Model
% Requirements: 1.3, 1.7, 1.8

function tests = test_generate_rocket
    tests = functiontests(localfunctions);
end

%% Test: Valid input produces correct output struct fields
function testValidInputProducesCorrectOutput(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;    % kg/s
    cfg.params.exit_velocity = 3000;    % m/s
    cfg.params.nozzle_diameter = 2.0;   % m
    cfg.sample_rate = 100;
    cfg.duration = 30;

    waveform = generate_rocket(cfg);

    % Verify all required output fields exist
    verifyTrue(testCase, isfield(waveform, 'pressure'));
    verifyTrue(testCase, isfield(waveform, 'time'));
    verifyTrue(testCase, isfield(waveform, 'sample_rate'));
    verifyTrue(testCase, isfield(waveform, 'source_type'));
    verifyTrue(testCase, isfield(waveform, 'params'));
    verifyTrue(testCase, isfield(waveform, 'metadata'));

    % Verify source_type
    verifyEqual(testCase, waveform.source_type, 'rocket');

    % Verify sample_rate
    verifyEqual(testCase, waveform.sample_rate, 100);

    % Verify pressure and time are 1xN row vectors
    verifyEqual(testCase, size(waveform.pressure, 1), 1);
    verifyEqual(testCase, size(waveform.time, 1), 1);
    verifyEqual(testCase, length(waveform.pressure), length(waveform.time));

    % Verify params are copied through
    verifyEqual(testCase, waveform.params.mass_flow_rate, 500);
    verifyEqual(testCase, waveform.params.exit_velocity, 3000);
    verifyEqual(testCase, waveform.params.nozzle_diameter, 2.0);
end

%% Test: Power concentration >= 90% in 0.5-2 Hz band
function testPowerConcentrationInBand(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = 60;  % Longer duration for better spectral resolution

    waveform = generate_rocket(cfg);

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

    % Requirement: >= 90% power in 0.5-2 Hz
    verifyGreaterThanOrEqual(testCase, power_ratio, 0.90);
end

%% Test: Invalid mass_flow_rate (<= 0) throws error
function testInvalidMassFlowRateThrows(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = -100;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = 10;

    verifyError(testCase, @() generate_rocket(cfg), 'generate_rocket:invalidMassFlowRate');
end

%% Test: Invalid exit_velocity (<= 0) throws error
function testInvalidExitVelocityThrows(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 0;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = 10;

    verifyError(testCase, @() generate_rocket(cfg), 'generate_rocket:invalidExitVelocity');
end

%% Test: Invalid nozzle_diameter (<= 0) throws error
function testInvalidNozzleDiameterThrows(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = -1;
    cfg.sample_rate = 100;
    cfg.duration = 10;

    verifyError(testCase, @() generate_rocket(cfg), 'generate_rocket:invalidNozzleDiameter');
end

%% Test: Missing params struct throws error
function testMissingParamsThrows(testCase)
    cfg.type = 'rocket';
    cfg.sample_rate = 100;
    cfg.duration = 10;

    verifyError(testCase, @() generate_rocket(cfg), 'generate_rocket:missingParams');
end

%% Test: Invalid duration throws error
function testInvalidDurationThrows(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = -5;

    verifyError(testCase, @() generate_rocket(cfg), 'generate_rocket:invalidDuration');
end

%% Test: Invalid sample rate throws error
function testInvalidSampleRateThrows(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 5000;  % exceeds 1000 Hz max
    cfg.duration = 10;

    verifyError(testCase, @() generate_rocket(cfg), 'generate_rocket:invalidSampleRate');
end

%% Test: Default sample rate (100 Hz) when not specified
function testDefaultSampleRate(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.duration = 10;

    waveform = generate_rocket(cfg);
    verifyEqual(testCase, waveform.sample_rate, 100);
end

%% Test: Changing parameters produces different waveform (Req 1.8)
function testParameterChangesAffectOutput(testCase)
    cfg1.type = 'rocket';
    cfg1.params.mass_flow_rate = 500;
    cfg1.params.exit_velocity = 3000;
    cfg1.params.nozzle_diameter = 2.0;
    cfg1.sample_rate = 100;
    cfg1.duration = 10;

    cfg2 = cfg1;
    cfg2.params.mass_flow_rate = 1000;  % Double mass flow

    w1 = generate_rocket(cfg1);
    w2 = generate_rocket(cfg2);

    % RMS pressure should differ with different mass flow rate
    rms1 = sqrt(mean(w1.pressure.^2));
    rms2 = sqrt(mean(w2.pressure.^2));
    verifyNotEqual(testCase, rms1, rms2);
end

%% Test: Metadata contains required model information
function testMetadataFields(testCase)
    cfg.type = 'rocket';
    cfg.params.mass_flow_rate = 500;
    cfg.params.exit_velocity = 3000;
    cfg.params.nozzle_diameter = 2.0;
    cfg.sample_rate = 100;
    cfg.duration = 10;

    waveform = generate_rocket(cfg);

    verifyTrue(testCase, isfield(waveform.metadata, 'model'));
    verifyTrue(testCase, isfield(waveform.metadata, 'acoustic_power_W'));
    verifyTrue(testCase, isfield(waveform.metadata, 'f_peak_physical_Hz'));
    verifyTrue(testCase, isfield(waveform.metadata, 'power_ratio_0p5_2Hz'));
    verifyTrue(testCase, contains(waveform.metadata.model, 'Eldred'));
end
