%% test_network_model.m - Unit tests for Network Model
% Tests for Task 9.5: Network model verification
% Requirements: 5.1-5.9
%
% Coverage:
%   1. TDOA computation matches expected delays for known geometry
%   2. Multilateration converges to correct source position for 3+ platforms
%   3. Compute bearing returns correct compass bearing for known geometries
%   4. Bearing intersection works for 2-platform case with sufficient crossing angle
%   5. Failure fallback when error ellipse exceeds threshold

function tests = test_network_model
    tests = functiontests(localfunctions);
end

%% ====================== Setup Fixture ======================

function testCase = setup(testCase)
% Create standard atmospheric profile for all tests
    atm = default_atmospheric_profile();
    testCase.TestData.atm_profile = atm;
end

%% ====================== TDOA Tests ======================

function test_tdoa_known_geometry(testCase)
% Verify TDOA values match expected time differences for known platform positions
% and known arrival times.
% Requirements: 5.1, 5.6

    atm_profile = testCase.TestData.atm_profile;

    % Create 3 platforms at known positions with known arrival times
    % Platform 1: closer to source -> arrives first
    % Platform 2: farther -> arrives later
    % Platform 3: farthest -> arrives last
    detections(1).time_of_arrival = 100.00;  % seconds
    detections(1).position = [0, 0];
    detections(1).platform_id = 'P1';

    detections(2).time_of_arrival = 100.50;  % 0.5 s later
    detections(2).position = [100, 0];
    detections(2).platform_id = 'P2';

    detections(3).time_of_arrival = 101.20;  % 1.2 s later than P1
    detections(3).position = [0, 100];
    detections(3).platform_id = 'P3';

    % Compute TDOA
    tdoa_matrix = compute_tdoa(detections, atm_profile);

    % Verify matrix dimensions
    verifySize(testCase, tdoa_matrix, [3, 3]);

    % Verify diagonal is zero
    verifyEqual(testCase, diag(tdoa_matrix), [0; 0; 0], 'AbsTol', 1e-12);

    % Verify antisymmetry: tdoa(i,j) = -tdoa(j,i)
    verifyEqual(testCase, tdoa_matrix, -tdoa_matrix', 'AbsTol', 1e-12);

    % Verify expected TDOA values (quantized to 10 ms resolution)
    % tdoa(1,2) = arrival(2) - arrival(1) = 0.50 s
    verifyEqual(testCase, tdoa_matrix(1,2), 0.50, 'AbsTol', 0.01);

    % tdoa(1,3) = arrival(3) - arrival(1) = 1.20 s
    verifyEqual(testCase, tdoa_matrix(1,3), 1.20, 'AbsTol', 0.01);

    % tdoa(2,3) = arrival(3) - arrival(2) = 0.70 s
    verifyEqual(testCase, tdoa_matrix(2,3), 0.70, 'AbsTol', 0.01);
end

function test_tdoa_quantization_10ms(testCase)
% Verify TDOA respects 10 ms timing resolution (100 Hz sampling)
% Requirements: 5.1, 5.6

    atm_profile = testCase.TestData.atm_profile;

    % Create detections with arrival times that should be quantized to 10 ms
    detections(1).time_of_arrival = 50.003;  % should quantize to 50.00
    detections(1).position = [0, 0];
    detections(1).platform_id = 'P1';

    detections(2).time_of_arrival = 50.057;  % should quantize to 50.06
    detections(2).position = [50, 0];
    detections(2).platform_id = 'P2';

    tdoa_matrix = compute_tdoa(detections, atm_profile);

    % Expected TDOA: 50.06 - 50.00 = 0.06 s (after quantization)
    verifyEqual(testCase, tdoa_matrix(1,2), 0.06, 'AbsTol', 1e-10);
end

%% ====================== Multilateration Tests ======================

function test_multilaterate_converges_4_platforms(testCase)
% Verify multilateration converges to correct source position for 4 platforms
% with consistent TDOA values computed from a known source location.
% Requirements: 5.1, 5.2, 5.6

    atm_profile = testCase.TestData.atm_profile;

    % Known source position
    true_source = [50, 80];  % km

    % 4 platform positions (well-separated for good geometry)
    platform_positions = [0, 0; 150, 0; 0, 150; 150, 150];  % km

    % Compute synthetic arrival times using approximate sound speed
    % Use compute_time_of_flight for each path to get realistic delays
    source_alt = 20;  % km (stratospheric)
    receiver_alt = 20;  % km

    arrival_times = zeros(1, 4);
    for i = 1:4
        src_3d = [true_source(1), true_source(2), source_alt];
        rcv_3d = [platform_positions(i,1), platform_positions(i,2), receiver_alt];
        tof = compute_time_of_flight(src_3d, rcv_3d, atm_profile);
        arrival_times(i) = tof.time_seconds;
    end

    % Build detections struct
    for i = 1:4
        detections(i).time_of_arrival = arrival_times(i);
        detections(i).position = platform_positions(i, :);
        detections(i).platform_id = sprintf('P%d', i);
    end

    % Compute TDOA matrix
    tdoa_matrix = compute_tdoa(detections, atm_profile);

    % Run multilateration
    loc_result = multilaterate(tdoa_matrix, detections, atm_profile);

    % Verify convergence
    verifyTrue(testCase, loc_result.success);

    % Verify source position is within 5 km of true source
    pos_error = norm(loc_result.source_position - true_source);
    verifyLessThan(testCase, pos_error, 5.0);  % < 5 km error
end

function test_multilaterate_converges_3_platforms(testCase)
% Verify multilateration works with minimum 3 platforms
% Requirements: 5.1, 5.2

    atm_profile = testCase.TestData.atm_profile;

    % Known source position
    true_source = [75, 50];  % km

    % 3 platform positions forming a triangle
    platform_positions = [0, 0; 150, 0; 75, 130];  % km

    % Compute synthetic arrival times
    source_alt = 20;
    receiver_alt = 20;

    arrival_times = zeros(1, 3);
    for i = 1:3
        src_3d = [true_source(1), true_source(2), source_alt];
        rcv_3d = [platform_positions(i,1), platform_positions(i,2), receiver_alt];
        tof = compute_time_of_flight(src_3d, rcv_3d, atm_profile);
        arrival_times(i) = tof.time_seconds;
    end

    % Build detections struct
    for i = 1:3
        detections(i).time_of_arrival = arrival_times(i);
        detections(i).position = platform_positions(i, :);
        detections(i).platform_id = sprintf('P%d', i);
    end

    % Compute TDOA matrix and multilaterate
    tdoa_matrix = compute_tdoa(detections, atm_profile);
    loc_result = multilaterate(tdoa_matrix, detections, atm_profile);

    % Verify convergence
    verifyTrue(testCase, loc_result.success);

    % Verify position accuracy within 5 km
    pos_error = norm(loc_result.source_position - true_source);
    verifyLessThan(testCase, pos_error, 5.0);
end

%% ====================== Bearing Tests ======================

function test_compute_bearing_north(testCase)
% Source directly north of platform -> bearing = 0 degrees
% Requirements: 5.3, 5.5

    platform_pos = [0, 0];
    source_pos = [0, 100];  % Due north (positive y)

    bearing = compute_bearing(platform_pos, source_pos);

    verifyEqual(testCase, bearing, 0, 'AbsTol', 1e-10);
end

function test_compute_bearing_east(testCase)
% Source directly east of platform -> bearing = 90 degrees
% Requirements: 5.3, 5.5

    platform_pos = [0, 0];
    source_pos = [100, 0];  % Due east (positive x)

    bearing = compute_bearing(platform_pos, source_pos);

    verifyEqual(testCase, bearing, 90, 'AbsTol', 1e-10);
end

function test_compute_bearing_south(testCase)
% Source directly south of platform -> bearing = 180 degrees
% Requirements: 5.3, 5.5

    platform_pos = [0, 0];
    source_pos = [0, -100];  % Due south (negative y)

    bearing = compute_bearing(platform_pos, source_pos);

    verifyEqual(testCase, bearing, 180, 'AbsTol', 1e-10);
end

function test_compute_bearing_west(testCase)
% Source directly west of platform -> bearing = 270 degrees
% Requirements: 5.3, 5.5

    platform_pos = [0, 0];
    source_pos = [-100, 0];  % Due west (negative x)

    bearing = compute_bearing(platform_pos, source_pos);

    verifyEqual(testCase, bearing, 270, 'AbsTol', 1e-10);
end

function test_compute_bearing_northeast(testCase)
% Source at 45 degrees (northeast) -> bearing = 45 degrees
% Requirements: 5.3, 5.5

    platform_pos = [0, 0];
    source_pos = [100, 100];  % Equal east and north

    bearing = compute_bearing(platform_pos, source_pos);

    verifyEqual(testCase, bearing, 45, 'AbsTol', 1e-10);
end

%% ====================== Bearing Intersection Tests ======================

function test_bearing_intersection_perpendicular(testCase)
% Two platforms with bearings crossing at 90 degrees
% Requirements: 5.3, 5.5, 5.9

    % Platform 1 at origin, bearing pointing east (90 deg)
    % Platform 2 at (100, 0), bearing pointing north (0 deg)
    % These lines intersect at (100, 0) + north direction crosses
    % P1 at (0,0) bearing 90 -> line goes east along x-axis
    % P2 at (100,-50) bearing 0 -> line goes north along y-axis from (100,-50)
    % Intersection: x=100 from P2's x position, y=0 from P1's y direction
    % Actually let's pick a cleaner setup:

    % Platform 1 at (0, 0), bearing 45 (northeast)
    % Platform 2 at (100, 0), bearing 315 (northwest)
    % They should intersect at (50, 50)
    platform1_pos = [0, 0];
    bearing1 = 45;  % NE direction
    platform2_pos = [100, 0];
    bearing2 = 315;  % NW direction

    result = bearing_intersection(platform1_pos, bearing1, platform2_pos, bearing2);

    % Verify success
    verifyTrue(testCase, result.success);

    % Crossing angle should be 90 degrees (|45-315| wrapped to [0,180])
    verifyEqual(testCase, result.crossing_angle, 90, 'AbsTol', 1e-10);

    % Intersection at (50, 50)
    verifyEqual(testCase, result.source_position(1), 50, 'AbsTol', 0.1);
    verifyEqual(testCase, result.source_position(2), 50, 'AbsTol', 0.1);
end

function test_bearing_intersection_oblique(testCase)
% Two platforms with crossing angle > 15 degrees (but not perpendicular)
% Requirements: 5.3, 5.5, 5.9

    % Platform 1 at (0, 0), bearing 30 (NNE)
    % Platform 2 at (100, 0), bearing 330 (NNW)
    % Crossing angle = |30-330| => min(300, 60) = 60 degrees
    platform1_pos = [0, 0];
    bearing1 = 30;
    platform2_pos = [100, 0];
    bearing2 = 330;

    result = bearing_intersection(platform1_pos, bearing1, platform2_pos, bearing2);

    verifyTrue(testCase, result.success);
    verifyEqual(testCase, result.crossing_angle, 60, 'AbsTol', 1e-10);

    % Verify intersection is in reasonable location (north of the baseline)
    verifyGreaterThan(testCase, result.source_position(2), 0);
end

function test_bearing_intersection_shallow_angle_fails(testCase)
% Crossing angle < 15 degrees should fail
% Requirements: 5.9

    % Two nearly parallel bearings
    platform1_pos = [0, 0];
    bearing1 = 10;
    platform2_pos = [100, 0];
    bearing2 = 5;  % difference = 5 degrees < 15

    result = bearing_intersection(platform1_pos, bearing1, platform2_pos, bearing2);

    % Should fail due to shallow crossing angle
    verifyFalse(testCase, result.success);
    verifyLessThan(testCase, result.crossing_angle, 15);
end

%% ====================== Failure Fallback Tests ======================

function test_localization_failure_fallback_bearing_only(testCase)
% When max_error_km threshold is impossibly small, multilateration should
% report failure and fall back to bearing-only method.
% Requirements: 5.7, 5.8

    atm_profile = testCase.TestData.atm_profile;

    % Known source position
    true_source = [50, 80];

    % 3 platform positions
    platform_positions = [0, 0; 150, 0; 75, 130];

    % Compute synthetic arrival times
    source_alt = 20;
    receiver_alt = 20;
    arrival_times = zeros(1, 3);
    for i = 1:3
        src_3d = [true_source(1), true_source(2), source_alt];
        rcv_3d = [platform_positions(i,1), platform_positions(i,2), receiver_alt];
        tof = compute_time_of_flight(src_3d, rcv_3d, atm_profile);
        arrival_times(i) = tof.time_seconds;
    end

    % Compute bearings from each platform to source
    bearings = zeros(1, 3);
    for i = 1:3
        bearings(i) = compute_bearing(platform_positions(i,:), true_source);
    end

    % Build detections
    for i = 1:3
        detections(i).time_of_arrival = arrival_times(i);
        detections(i).position = platform_positions(i, :);
        detections(i).platform_id = sprintf('P%d', i);
        detections(i).bearing = bearings(i);
        detections(i).snr_dB = 15;
    end

    % Network config with impossibly small max_error_km threshold (0.001 km = 1 meter)
    % This ensures the error ellipse will always exceed the threshold
    network_config.topology = 'mesh';
    network_config.max_error_km = 0.001;  % 1 meter - impossibly tight
    network_config.sound_speed_uncertainty_km_s = 0.01;

    % Set up platforms in network_config (mesh requires super_pressure)
    sensor_cfg.freq_low = 0.05;
    sensor_cfg.freq_high = 20;
    sensor_cfg.num_channels = 3;
    sensor_cfg.adc_bits = 24;
    sensor_cfg.noise_floor_Pa = 0.002;
    for i = 1:3
        network_config.platforms(i).position = platform_positions(i, :);
        network_config.platforms(i).type = 'super_pressure';
        network_config.platforms(i).sensor_config = sensor_cfg;
    end

    % Run full network localization
    network_result = compute_network_localization(detections, network_config, atm_profile);

    % Should report failure due to error ellipse exceeding threshold
    verifyFalse(testCase, network_result.localization_success);

    % Should fall back to bearing_only method
    verifyEqual(testCase, network_result.method_used, 'bearing_only');

    % Bearings should still be reported
    verifyEqual(testCase, length(network_result.bearings), 3);
end
