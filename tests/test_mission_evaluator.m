%% Test Suite: Mission Evaluator - P_d and Confidence Intervals (Task 10.1)
% Validates: Requirements 7.1

function tests = test_mission_evaluator
    tests = functiontests(localfunctions);
end

%% Helper function to create scenario_results with specified detection pattern
function results = create_trial_results(num_trials, detected_flags)
    % detected_flags is a logical array of length num_trials
    results = struct('detection_result', cell(1, num_trials));
    for i = 1:num_trials
        results(i).detection_result.detected = detected_flags(i);
    end
end

%% Helper function to create a minimal eval_config
function cfg = create_eval_config(num_trials)
    cfg.num_trials = num_trials;
    cfg.accuracy_threshold_km = 10;
    cfg.min_platforms = 3;
    cfg.reference_spectra = struct();
    cfg.cost_params.capital = 15000;
    cfg.cost_params.sustainment_per_day = 50;
    cfg.cost_params.mtbf_days = 60;
    cfg.cost_params.service_life_days = 90;
end

%% Test: P_d = 1.0 when all trials detect
function testPdAllDetected(testCase)
    num_trials = 200;
    detected_flags = true(1, num_trials);
    results = create_trial_results(num_trials, detected_flags);
    cfg = create_eval_config(num_trials);

    metrics = evaluate_mission(results, cfg);

    verifyEqual(testCase, metrics.P_d, 1.0, 'AbsTol', 1e-12);
    % CI upper bound should be exactly 1.0
    verifyEqual(testCase, metrics.P_d_ci95(2), 1.0, 'AbsTol', 1e-12);
    % CI lower bound should be close to 1.0 but less than 1.0
    verifyGreaterThan(testCase, metrics.P_d_ci95(1), 0.95);
    verifyLessThanOrEqual(testCase, metrics.P_d_ci95(1), 1.0);
end

%% Test: P_d = 0.0 when no trials detect
function testPdNoneDetected(testCase)
    num_trials = 200;
    detected_flags = false(1, num_trials);
    results = create_trial_results(num_trials, detected_flags);
    cfg = create_eval_config(num_trials);

    metrics = evaluate_mission(results, cfg);

    verifyEqual(testCase, metrics.P_d, 0.0, 'AbsTol', 1e-12);
    % CI lower bound should be exactly 0.0
    verifyEqual(testCase, metrics.P_d_ci95(1), 0.0, 'AbsTol', 1e-12);
    % CI upper bound should be close to 0.0 but greater than 0.0
    verifyLessThan(testCase, metrics.P_d_ci95(2), 0.05);
    verifyGreaterThanOrEqual(testCase, metrics.P_d_ci95(2), 0.0);
end

%% Test: P_d = 0.5 when half detect, CI contains 0.5
function testPdHalfDetected(testCase)
    num_trials = 200;
    detected_flags = [true(1, 100), false(1, 100)];
    results = create_trial_results(num_trials, detected_flags);
    cfg = create_eval_config(num_trials);

    metrics = evaluate_mission(results, cfg);

    verifyEqual(testCase, metrics.P_d, 0.5, 'AbsTol', 1e-12);
    % 95% CI should contain 0.5
    verifyLessThanOrEqual(testCase, metrics.P_d_ci95(1), 0.5);
    verifyGreaterThanOrEqual(testCase, metrics.P_d_ci95(2), 0.5);
    % CI should be reasonable (not too wide for n=200)
    ci_width = metrics.P_d_ci95(2) - metrics.P_d_ci95(1);
    verifyLessThan(testCase, ci_width, 0.2);
end

%% Test: CI width decreases with more trials
function testCiWidthDecreasesWithMoreTrials(testCase)
    % Run with 100 trials (P_d ~ 0.5)
    num_trials_small = 100;
    detected_small = [true(1, 50), false(1, 50)];
    results_small = create_trial_results(num_trials_small, detected_small);
    cfg_small = create_eval_config(num_trials_small);
    metrics_small = evaluate_mission(results_small, cfg_small);
    ci_width_small = metrics_small.P_d_ci95(2) - metrics_small.P_d_ci95(1);

    % Run with 1000 trials (P_d ~ 0.5)
    num_trials_large = 1000;
    detected_large = [true(1, 500), false(1, 500)];
    results_large = create_trial_results(num_trials_large, detected_large);
    cfg_large = create_eval_config(num_trials_large);
    metrics_large = evaluate_mission(results_large, cfg_large);
    ci_width_large = metrics_large.P_d_ci95(2) - metrics_large.P_d_ci95(1);

    % CI width should be smaller for more trials
    verifyGreaterThan(testCase, ci_width_small, ci_width_large);
end

%% Test: num_trials validation - below range
function testInvalidNumTrialsBelowRange(testCase)
    num_trials = 50; % below minimum of 100
    detected_flags = true(1, num_trials);
    results = create_trial_results(num_trials, detected_flags);
    cfg = create_eval_config(num_trials);

    verifyError(testCase, @() evaluate_mission(results, cfg), ...
        'evaluate_mission:invalidNumTrials');
end

%% Test: num_trials validation - above range
function testInvalidNumTrialsAboveRange(testCase)
    num_trials = 20000; % above maximum of 10000
    detected_flags = true(1, num_trials);
    results = create_trial_results(num_trials, detected_flags);
    cfg = create_eval_config(num_trials);

    verifyError(testCase, @() evaluate_mission(results, cfg), ...
        'evaluate_mission:invalidNumTrials');
end

%% Test: Uninitialized metrics fields are NaN
function testUninitializedFieldsAreNaN(testCase)
    num_trials = 100;
    detected_flags = true(1, num_trials);
    results = create_trial_results(num_trials, detected_flags);
    cfg = create_eval_config(num_trials);

    metrics = evaluate_mission(results, cfg);

    verifyTrue(testCase, isnan(metrics.P_CI));
    verifyTrue(testCase, isnan(metrics.area_coverage_km2_hr));
    verifyTrue(testCase, isnan(metrics.T_L_seconds));
    verifyTrue(testCase, isnan(metrics.bearing_accuracy_rms_deg));
    verifyTrue(testCase, isnan(metrics.min_detectable_Pa));
    verifyTrue(testCase, isnan(metrics.network_availability));
    verifyTrue(testCase, isnan(metrics.cost_per_detection));
    verifyTrue(testCase, isnan(metrics.cost_per_day_coverage));
end

%% Test: trial count mismatch throws error
function testTrialCountMismatch(testCase)
    num_trials = 100;
    detected_flags = true(1, 150); % mismatch: 150 results but config says 100
    results = create_trial_results(150, detected_flags);
    cfg = create_eval_config(num_trials);

    verifyError(testCase, @() evaluate_mission(results, cfg), ...
        'evaluate_mission:trialMismatch');
end
