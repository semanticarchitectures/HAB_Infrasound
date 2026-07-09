function metrics = evaluate_mission(scenario_results, eval_config)
% EVALUATE_MISSION Computes MOE and MOP across Monte Carlo trials.
%
% Input:
%   scenario_results - struct array (one per trial), each with:
%     .detection_result - struct with .detected (logical)
%   eval_config      - struct:
%     .num_trials          - scalar (100-10000)
%     .accuracy_threshold_km - scalar
%     .min_platforms       - scalar
%     .reference_spectra   - struct (source type library for P_CI)
%     .cost_params         - struct: .capital, .sustainment_per_day, .mtbf_days, .service_life_days
%
% Output:
%   metrics (struct):
%     .P_d                      - scalar (0-1)
%     .P_d_ci95                 - [lower, upper] 95% confidence interval
%     .P_CI                     - scalar (0-1)
%     .area_coverage_km2_hr     - scalar
%     .T_L_seconds              - scalar
%     .bearing_accuracy_rms_deg - scalar
%     .min_detectable_Pa        - scalar
%     .network_availability     - scalar (0-1)
%     .cost_per_detection       - scalar (monetary units)
%     .cost_per_day_coverage    - scalar (monetary units)

    % Validate num_trials
    if ~isfield(eval_config, 'num_trials')
        error('evaluate_mission:missingField', 'eval_config.num_trials is required.');
    end
    num_trials = eval_config.num_trials;
    if ~isscalar(num_trials) || num_trials < 100 || num_trials > 10000
        error('evaluate_mission:invalidNumTrials', ...
            'num_trials must be a scalar in the range [100, 10000]. Got: %g', num_trials);
    end
    num_trials = round(num_trials); % Ensure integer

    % Validate scenario_results length matches num_trials
    if numel(scenario_results) ~= num_trials
        error('evaluate_mission:trialMismatch', ...
            'Number of scenario_results (%d) does not match num_trials (%d).', ...
            numel(scenario_results), num_trials);
    end

    % Compute P_d: fraction of trials where detection threshold was exceeded
    num_detected = 0;
    for i = 1:num_trials
        if isfield(scenario_results(i), 'detection_result') && ...
           isfield(scenario_results(i).detection_result, 'detected') && ...
           scenario_results(i).detection_result.detected
            num_detected = num_detected + 1;
        end
    end
    P_d = num_detected / num_trials;

    % Compute 95% confidence interval using Clopper-Pearson exact binomial method
    alpha = 0.05;
    P_d_ci95 = clopper_pearson_ci(num_detected, num_trials, alpha);

    % Initialize metrics struct with computed P_d values and NaN placeholders
    % for fields that will be computed in tasks 10.2 and 10.3
    metrics.P_d = P_d;
    metrics.P_d_ci95 = P_d_ci95;
    metrics.P_CI = NaN;
    metrics.area_coverage_km2_hr = NaN;
    metrics.T_L_seconds = NaN;
    metrics.bearing_accuracy_rms_deg = NaN;
    metrics.min_detectable_Pa = NaN;
    metrics.network_availability = NaN;
    metrics.cost_per_detection = NaN;
    metrics.cost_per_day_coverage = NaN;
end

function ci = clopper_pearson_ci(k, n, alpha)
% CLOPPER_PEARSON_CI Computes Clopper-Pearson exact binomial confidence interval.
%
% Uses the relationship between the binomial distribution and the Beta
% distribution (via the incomplete beta function) to compute exact bounds.
%
% Input:
%   k     - number of successes
%   n     - number of trials
%   alpha - significance level (e.g., 0.05 for 95% CI)
%
% Output:
%   ci    - [lower, upper] confidence interval bounds

    if k == 0
        lower = 0;
    else
        lower = betainv(alpha / 2, k, n - k + 1);
    end

    if k == n
        upper = 1;
    else
        upper = betainv(1 - alpha / 2, k + 1, n - k);
    end

    ci = [lower, upper];
end
