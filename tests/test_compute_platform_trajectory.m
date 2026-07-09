function tests = test_compute_platform_trajectory
% TEST_COMPUTE_PLATFORM_TRAJECTORY Unit tests for compute_platform_trajectory
% Tests zero-pressure drift and super-pressure station-keeping models.
%
% Validates: Requirements 4.5, 4.6

    tests = functiontests(localfunctions);
end

%% Setup
function setup(testCase)
    % Add project paths
    project_root = fileparts(fileparts(mfilename('fullpath')));
    addpath(fullfile(project_root, 'platform'));
    addpath(fullfile(project_root, 'config'));

    % Create a simple atmospheric profile for testing
    atm_profile.source = 'test';
    atm_profile.altitude_km = 0:1:80;
    % Uniform 20 m/s wind blowing from the east (90 degrees) at all altitudes
    atm_profile.wind_speed_ms = 20 * ones(1, 81);
    atm_profile.wind_dir_deg = 90 * ones(1, 81);
    atm_profile.temperature_K = 250 * ones(1, 81);
    atm_profile.density_kgm3 = 0.04 * ones(1, 81);
    atm_profile.pressure_Pa = 5000 * ones(1, 81);
    atm_profile.humidity_pct = zeros(1, 81);
    atm_profile.version = 'test-1.0';

    testCase.TestData.atm_profile = atm_profile;
end

%% Test: Zero-pressure passive drift basic behavior
function test_zero_pressure_drift_basic(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'zero_pressure';
    config.position = [0, 0];
    config.altitude_km = 20;

    duration = 600;  % 10 minutes
    time_step = 60;  % 1 minute

    traj = compute_platform_trajectory(config, atm, duration, time_step);

    % Should have 11 time steps (0, 60, 120, ..., 600)
    verifyEqual(testCase, length(traj.time), 11);
    verifyEqual(testCase, size(traj.position_history, 1), 11);
    verifyEqual(testCase, size(traj.position_history, 2), 2);

    % Initial position should be [0, 0]
    verifyEqual(testCase, traj.position_history(1, :), [0, 0]);

    % Platform type should be preserved
    verifyEqual(testCase, traj.platform_type, 'zero_pressure');

    % Drift speed should be approximately wind speed (20 m/s)
    verifyEqual(testCase, traj.drift_speed_ms, 20, 'RelTol', 0.01);
end

%% Test: Zero-pressure drift direction matches wind
function test_zero_pressure_drift_direction(testCase)
    atm = testCase.TestData.atm_profile;
    % Wind blowing from 90 degrees (east): v_x = speed*sin(90) = speed, v_y = speed*cos(90) = 0
    % So the platform should drift in the +x direction

    config.type = 'zero_pressure';
    config.position = [0, 0];
    config.altitude_km = 20;

    duration = 600;
    time_step = 60;

    traj = compute_platform_trajectory(config, atm, duration, time_step);

    % Final x should be positive (drifting in +x direction)
    verifyGreaterThan(testCase, traj.position_history(end, 1), 0);

    % Final y should be approximately 0 (no y-component for 90-deg wind)
    verifyEqual(testCase, traj.position_history(end, 2), 0, 'AbsTol', 1e-10);
end

%% Test: Zero-pressure displacement increases over time
function test_zero_pressure_displacement_increases(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'zero_pressure';
    config.position = [100, 200];
    config.altitude_km = 25;

    duration = 3600;  % 1 hour
    time_step = 60;

    traj = compute_platform_trajectory(config, atm, duration, time_step);

    % Max displacement should be positive and equal to final displacement
    verifyGreaterThan(testCase, traj.max_displacement_km, 0);

    % Expected displacement: 20 m/s * 3600 s / 1000 = 72 km
    expected_displacement = 20 * 3600 / 1000;
    verifyEqual(testCase, traj.max_displacement_km, expected_displacement, 'RelTol', 0.01);
end

%% Test: Super-pressure station-keeping stays within radius
function test_super_pressure_within_radius(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'super_pressure';
    config.position = [50, 50];
    config.altitude_km = 20;
    config.station_keep_radius_km = 5;

    duration = 7200;  % 2 hours
    time_step = 60;

    traj = compute_platform_trajectory(config, atm, duration, time_step);

    % All positions should be within radius of initial position
    displacements = sqrt((traj.position_history(:,1) - 50).^2 + ...
                         (traj.position_history(:,2) - 50).^2);
    verifyLessThanOrEqual(testCase, max(displacements), 5.0 + 1e-10);

    % Max displacement should respect the radius
    verifyLessThanOrEqual(testCase, traj.max_displacement_km, 5.0 + 1e-10);
end

%% Test: Super-pressure reaches boundary under persistent wind
function test_super_pressure_reaches_boundary(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'super_pressure';
    config.position = [0, 0];
    config.altitude_km = 20;
    config.station_keep_radius_km = 2;

    % Long duration with strong wind should push to boundary
    duration = 3600;
    time_step = 60;

    traj = compute_platform_trajectory(config, atm, duration, time_step);

    % Should reach near the boundary (within 10% of radius) given strong persistent wind
    verifyGreaterThan(testCase, traj.max_displacement_km, 1.5);
    verifyLessThanOrEqual(testCase, traj.max_displacement_km, 2.0 + 1e-10);
end

%% Test: Default time step is 60 seconds
function test_default_time_step(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'zero_pressure';
    config.position = [0, 0];
    config.altitude_km = 20;

    duration = 300;  % 5 minutes
    traj = compute_platform_trajectory(config, atm, duration);

    % With default time_step=60, should have 6 points (0, 60, 120, 180, 240, 300)
    verifyEqual(testCase, length(traj.time), 6);
end

%% Test: Output struct has required fields
function test_output_fields(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'zero_pressure';
    config.position = [10, 20];
    config.altitude_km = 18;

    traj = compute_platform_trajectory(config, atm, 120, 60);

    verifyTrue(testCase, isfield(traj, 'position_history'));
    verifyTrue(testCase, isfield(traj, 'time'));
    verifyTrue(testCase, isfield(traj, 'drift_speed_ms'));
    verifyTrue(testCase, isfield(traj, 'max_displacement_km'));
    verifyTrue(testCase, isfield(traj, 'platform_type'));
end

%% Test: Wind interpolation at altitude
function test_wind_interpolation(testCase)
    % Create atmospheric profile with altitude-varying wind
    atm.source = 'test';
    atm.altitude_km = 0:1:80;
    % Wind: 10 m/s at 20 km, 30 m/s at 25 km (linear ramp)
    wind = zeros(1, 81);
    wind(21) = 10;  % index 21 = 20 km
    wind(26) = 30;  % index 26 = 25 km
    % Linear interpolation between
    for i = 22:25
        wind(i) = 10 + (30 - 10) * ((i-21) / 5);
    end
    atm.wind_speed_ms = wind;
    atm.wind_dir_deg = zeros(1, 81);  % North (0 degrees)
    atm.temperature_K = 250 * ones(1, 81);
    atm.density_kgm3 = 0.04 * ones(1, 81);
    atm.pressure_Pa = 5000 * ones(1, 81);
    atm.humidity_pct = zeros(1, 81);
    atm.version = 'test-1.0';

    config.type = 'zero_pressure';
    config.position = [0, 0];
    config.altitude_km = 22.5;  % Should interpolate between 20 and 25 km

    traj = compute_platform_trajectory(config, atm, 600, 60);

    % Wind direction is 0 (north): v_x = speed*sin(0) = 0, v_y = speed*cos(0) = speed
    % Final x should be ~0
    verifyEqual(testCase, traj.position_history(end, 1), 0, 'AbsTol', 1e-10);
    % Final y should be positive (drifting northward)
    verifyGreaterThan(testCase, traj.position_history(end, 2), 0);
end

%% Test: Invalid platform type error
function test_invalid_type_error(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'invalid_type';
    config.position = [0, 0];
    config.altitude_km = 20;

    verifyError(testCase, ...
        @() compute_platform_trajectory(config, atm, 600, 60), ...
        'compute_platform_trajectory:invalidType');
end

%% Test: Invalid altitude error
function test_invalid_altitude_error(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'zero_pressure';
    config.position = [0, 0];
    config.altitude_km = 10;  % Below valid range

    verifyError(testCase, ...
        @() compute_platform_trajectory(config, atm, 600, 60), ...
        'compute_platform_trajectory:invalidAltitude');
end

%% Test: Missing station-keeping radius for super-pressure
function test_missing_radius_error(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'super_pressure';
    config.position = [0, 0];
    config.altitude_km = 20;
    % Deliberately omit station_keep_radius_km

    verifyError(testCase, ...
        @() compute_platform_trajectory(config, atm, 600, 60), ...
        'compute_platform_trajectory:missingField');
end

%% Test: Zero-pressure has no station-keeping (displacement grows linearly)
function test_zero_pressure_no_station_keeping(testCase)
    atm = testCase.TestData.atm_profile;

    config.type = 'zero_pressure';
    config.position = [0, 0];
    config.altitude_km = 20;

    % Run for a long time — displacement should grow without bound
    duration = 36000;  % 10 hours
    time_step = 600;   % 10-minute steps

    traj = compute_platform_trajectory(config, atm, duration, time_step);

    % Displacement should be large: 20 m/s * 36000 s / 1000 = 720 km
    expected = 20 * 36000 / 1000;
    verifyEqual(testCase, traj.max_displacement_km, expected, 'RelTol', 0.01);
end
