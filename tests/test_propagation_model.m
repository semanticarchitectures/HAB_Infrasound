%% test_propagation_model.m - Unit tests for Propagation Model
% Tests for Task 3.8: Propagation model verification
% Requirements: 2.1-2.10

function tests = test_propagation_model
    tests = functiontests(localfunctions);
end

%% ====================== Setup Fixture ======================

function testCase = setup(testCase)
% Create standard atmospheric profile fixture (0-80 km) for all tests
    atm = struct();
    atm.source = 'NRLMSISE';
    atm.altitude_km = 0:1:80;
    A = length(atm.altitude_km);
    alt = atm.altitude_km;

    % ISA temperature profile
    T = zeros(1, A);
    for i = 1:A
        z = alt(i);
        if z <= 11
            T(i) = 288.15 - 6.5 * z;
        elseif z <= 20
            T(i) = 216.65;
        elseif z <= 32
            T(i) = 216.65 + 1.0 * (z - 20);
        elseif z <= 47
            T(i) = 228.65 + 2.8 * (z - 32);
        elseif z <= 51
            T(i) = 270.65;
        elseif z <= 71
            T(i) = 270.65 - 2.8 * (z - 51);
        else
            T(i) = 214.65 - 2.0 * (z - 71);
        end
    end
    atm.temperature_K = T;

    % Wind: westerly with stratospheric enhancement
    wind = 5 + 25 * exp(-((alt - 11) / 4).^2) + 35 * exp(-((alt - 55) / 10).^2);
    atm.wind_speed_ms = wind;
    atm.wind_dir_deg = 270 * ones(1, A) + 10 * sin(2 * pi * alt / 40);

    % Pressure (barometric formula)
    P = 101325 * exp(-alt / 7.4);
    atm.pressure_Pa = P;

    % Density from ideal gas law
    R_air = 287.05;
    atm.density_kgm3 = P ./ (R_air * T);

    % Humidity (negligible above tropopause)
    atm.humidity_pct = max(0, 50 * exp(-alt / 3));

    % Metadata
    atm.region.lat_range = [-90, 90];
    atm.region.lon_range = [-180, 180];
    atm.time_period.start = datetime('2024-01-01');
    atm.time_period.end = datetime('2024-01-01') + hours(6);
    atm.version = '1.0-test';

    testCase.TestData.atm_profile = atm;
end

%% ====================== Test 1: Transmission Loss Increases with Range ======================

function testTransmissionLossIncreasesWithRange(testCase)
% Verify TL at 10 km < TL at 100 km < TL at 500 km
    atm = testCase.TestData.atm_profile;

    ranges_km = [10, 100, 500];
    TL_values = zeros(1, 3);

    for i = 1:3
        source_pos = [0, 0, 20];
        receiver_pos = [ranges_km(i), 0, 20];

        % Create a 1 Hz waveform (ray-trace regime)
        fs = 100;
        duration = 10;
        t = 0:1/fs:(duration - 1/fs);
        pressure = sin(2 * pi * 1.0 * t);
        waveform.pressure = pressure;
        waveform.time = t;
        waveform.sample_rate = fs;

        prop_config.source_pos = source_pos;
        prop_config.receiver_pos = receiver_pos;
        prop_config.method = 'ray_trace';
        prop_config.reference_range = 1;

        result = propagate_signal(waveform, prop_config, atm);
        TL_values(i) = result.transmission_loss_dB;
    end

    % TL must be strictly increasing with range
    verifyGreaterThan(testCase, TL_values(2), TL_values(1));
    verifyGreaterThan(testCase, TL_values(3), TL_values(2));
end

%% ====================== Test 2: Time-of-Flight Scales with Distance ======================

function testTimeOfFlightScalesWithDistance(testCase)
% Double distance should approximately double time-of-flight
    atm = testCase.TestData.atm_profile;

    source_pos = [0, 0, 20];

    % Range 1: 100 km
    receiver_pos_1 = [100, 0, 20];
    tof1 = compute_time_of_flight(source_pos, receiver_pos_1, atm);

    % Range 2: 200 km (double)
    receiver_pos_2 = [200, 0, 20];
    tof2 = compute_time_of_flight(source_pos, receiver_pos_2, atm);

    % Ratio should be approximately 2.0 (within 10% tolerance for
    % wind and path geometry effects)
    ratio = tof2.time_seconds / tof1.time_seconds;
    verifyGreaterThan(testCase, ratio, 1.8);
    verifyLessThan(testCase, ratio, 2.2);

    % Also verify the effective speed is physically reasonable (250-400 m/s)
    verifyGreaterThan(testCase, tof1.effective_speed_ms, 250);
    verifyLessThan(testCase, tof1.effective_speed_ms, 400);
end

%% ====================== Test 3: Duct Advantage >= 10 dB ======================

function testDuctAdvantageAtLeast10dB(testCase)
% Duct-captured paths must show >= 10 dB advantage over free-field.
% Uses a custom atmosphere with a wind peak at ~22 km to create a proper
% stratospheric duct (local c_eff maximum within the 15-30 km band).
    atm = testCase.TestData.atm_profile;

    % Add strong wind peak at 22 km to create local c_eff maximum in duct band
    alt = atm.altitude_km;
    duct_wind = 60 * exp(-((alt - 22) / 3).^2);
    atm.wind_speed_ms = duct_wind;
    % Set wind direction so that cosd(wind_dir - propagation_azimuth) = +1
    % Propagation azimuth for receiver at [500,0,20] from [0,0,20] is
    % atan2d(500, 0) = 90 degrees. So wind_dir = 90 gives cosd(0) = 1.
    atm.wind_dir_deg = 90 * ones(size(alt));

    source_pos = [0, 0, 20];
    receiver_pos = [500, 0, 20];

    config.reference_range_km = 1;
    config.duct_altitude_range_km = [15, 30];

    duct_result = model_stratospheric_duct(source_pos, receiver_pos, atm, config);

    % Verify the path is identified as ducted
    verifyTrue(testCase, duct_result.is_ducted);

    % Duct advantage must be >= 10 dB
    verifyGreaterThanOrEqual(testCase, duct_result.duct_advantage_dB, 10.0);

    % Also verify ducted TL < free-field TL
    verifyLessThan(testCase, duct_result.ducted_TL_dB, duct_result.free_field_TL_dB);
end

%% ====================== Test 4: Method Auto-Selection ======================

function testMethodAutoSelection(testCase)
% 1 Hz signal -> ray_trace; 0.1 Hz signal -> PE
    atm = testCase.TestData.atm_profile;

    source_pos = [0, 0, 20];
    receiver_pos = [100, 0, 20];
    prop_config.source_pos = source_pos;
    prop_config.receiver_pos = receiver_pos;
    prop_config.method = 'auto';
    prop_config.reference_range = 1;

    % High-frequency signal (1 Hz) should select ray_trace
    fs = 100;
    duration = 10;
    t = 0:1/fs:(duration - 1/fs);

    waveform_high.pressure = sin(2 * pi * 1.0 * t);
    waveform_high.time = t;
    waveform_high.sample_rate = fs;

    result_high = propagate_signal(waveform_high, prop_config, atm);
    verifySubstring(testCase, result_high.method_used, 'ray_trace');

    % Low-frequency signal (0.1 Hz) should select PE
    waveform_low.pressure = sin(2 * pi * 0.1 * t);
    waveform_low.time = t;
    waveform_low.sample_rate = fs;

    result_low = propagate_signal(waveform_low, prop_config, atm);
    verifySubstring(testCase, result_low.method_used, 'pe');
end

%% ====================== Test 5: Geometric Attenuation Matches compute_attenuation ======================

function testGeometricAttenuationFormula(testCase)
% Verify 20*log10(r/r_ref) matches compute_attenuation geometric loss output
    atm = testCase.TestData.atm_profile;

    ranges_km = [10, 50, 200, 1000];
    freq_Hz = 1.0;
    ref_range = 1.0;

    config.reference_range_km = ref_range;
    config.path_altitude_km = 20;

    for i = 1:length(ranges_km)
        r = ranges_km(i);
        expected_geometric_dB = 20 * log10(r / ref_range);

        atten = compute_attenuation(r, freq_Hz, atm, config);

        % Geometric component should match 20*log10(r/r_ref) exactly
        verifyEqual(testCase, atten.geometric_loss_dB, expected_geometric_dB, ...
            'RelTol', 1e-10);
    end
end

%% ====================== Test 6: Range Validation Rejects > 4000 km ======================

function testRangeValidationRejectsExcess(testCase)
% propagate_signal should reject range > 4000 km with error
    atm = testCase.TestData.atm_profile;

    fs = 100;
    duration = 10;
    t = 0:1/fs:(duration - 1/fs);
    waveform.pressure = sin(2 * pi * 1.0 * t);
    waveform.time = t;
    waveform.sample_rate = fs;

    prop_config.source_pos = [0, 0, 20];
    prop_config.receiver_pos = [4500, 0, 20];  % > 4000 km
    prop_config.method = 'ray_trace';
    prop_config.reference_range = 1;

    verifyError(testCase, ...
        @() propagate_signal(waveform, prop_config, atm), ...
        'propagate_signal:rangeExceeded');
end

%% ====================== Test 7: Output Struct Has Required Fields ======================

function testOutputStructHasRequiredFields(testCase)
% propagate_signal output must have all required fields per design
    atm = testCase.TestData.atm_profile;

    fs = 100;
    duration = 10;
    t = 0:1/fs:(duration - 1/fs);
    waveform.pressure = sin(2 * pi * 1.0 * t);
    waveform.time = t;
    waveform.sample_rate = fs;

    prop_config.source_pos = [0, 0, 20];
    prop_config.receiver_pos = [100, 0, 20];
    prop_config.method = 'ray_trace';
    prop_config.reference_range = 1;

    result = propagate_signal(waveform, prop_config, atm);

    % All required output fields must exist
    verifyTrue(testCase, isfield(result, 'pressure'));
    verifyTrue(testCase, isfield(result, 'time'));
    verifyTrue(testCase, isfield(result, 'time_of_flight'));
    verifyTrue(testCase, isfield(result, 'transmission_loss_dB'));
    verifyTrue(testCase, isfield(result, 'arrival_azimuth'));
    verifyTrue(testCase, isfield(result, 'arrival_elevation'));
    verifyTrue(testCase, isfield(result, 'slant_range'));
    verifyTrue(testCase, isfield(result, 'method_used'));
    verifyTrue(testCase, isfield(result, 'shadow_zones'));
    verifyTrue(testCase, isfield(result, 'caustic_zones'));

    % Verify pressure is attenuated (should be smaller than input)
    verifyLessThan(testCase, max(abs(result.pressure)), max(abs(waveform.pressure)));

    % Verify time is shifted by time-of-flight
    verifyGreaterThan(testCase, result.time(1), waveform.time(1));

    % Verify scalar outputs are reasonable
    verifyGreaterThan(testCase, result.time_of_flight, 0);
    verifyGreaterThanOrEqual(testCase, result.transmission_loss_dB, 0);
    verifyGreaterThanOrEqual(testCase, result.arrival_azimuth, 0);
    verifyLessThanOrEqual(testCase, result.arrival_azimuth, 360);
    verifyGreaterThan(testCase, result.slant_range, 0);
end
