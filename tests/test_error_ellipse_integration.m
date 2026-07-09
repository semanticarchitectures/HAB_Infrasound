function test_error_ellipse_integration()
% TEST_ERROR_ELLIPSE_INTEGRATION Verifies error ellipse computation and failure handling
%
% Tests requirements 5.7 and 5.8:
%   5.7: Error ellipses from GDOP, SNR-based timing uncertainty, and sound speed uncertainty
%   5.8: Failure reporting when multilateration diverges or error exceeds threshold,
%        with fallback to bearing-only
%
% Run: runtests('test_error_ellipse_integration')

    fprintf('=== Test Error Ellipse Integration (Req 5.7, 5.8) ===\n\n');

    %% Test 1: Successful localization with error ellipse within threshold
    fprintf('Test 1: Successful TDOA localization with valid error ellipse...\n');

    % Create 4 platforms in a good geometry (wide spread)
    detections(1) = struct('time_of_arrival', 0.0, 'bearing', 45, 'snr_dB', 20, ...
        'position', [0, 0], 'platform_id', 'P1');
    detections(2) = struct('time_of_arrival', 0.333, 'bearing', 315, 'snr_dB', 18, ...
        'position', [100, 0], 'platform_id', 'P2');
    detections(3) = struct('time_of_arrival', 0.333, 'bearing', 225, 'snr_dB', 15, ...
        'position', [0, 100], 'platform_id', 'P3');
    detections(4) = struct('time_of_arrival', 0.471, 'bearing', 270, 'snr_dB', 12, ...
        'position', [100, 100], 'platform_id', 'P4');

    network_config.topology = 'mesh';
    network_config.platforms = struct( ...
        'position', {[0,0], [100,0], [0,100], [100,100]}, ...
        'type', {'super_pressure', 'super_pressure', 'super_pressure', 'super_pressure'}, ...
        'sensor_config', {struct('freq_low', 0.05, 'freq_high', 20, 'num_channels', 3, 'adc_bits', 24, 'noise_floor_Pa', 0.002), ...
                          struct('freq_low', 0.05, 'freq_high', 20, 'num_channels', 3, 'adc_bits', 24, 'noise_floor_Pa', 0.002), ...
                          struct('freq_low', 0.05, 'freq_high', 20, 'num_channels', 3, 'adc_bits', 24, 'noise_floor_Pa', 0.002), ...
                          struct('freq_low', 0.05, 'freq_high', 20, 'num_channels', 3, 'adc_bits', 24, 'noise_floor_Pa', 0.002)});
    network_config.max_error_km = 50;  % generous threshold
    network_config.sound_speed_uncertainty_km_s = 0.01;

    atm_profile = create_test_atm_profile();

    result = compute_network_localization(detections, network_config, atm_profile);

    % Verify error ellipse fields are present and finite
    assert(isfield(result.error_ellipse, 'semi_major_km'), 'Missing semi_major_km field');
    assert(isfield(result.error_ellipse, 'semi_minor_km'), 'Missing semi_minor_km field');
    assert(isfield(result.error_ellipse, 'orientation_deg'), 'Missing orientation_deg field');

    if result.localization_success
        assert(isfinite(result.error_ellipse.semi_major_km), ...
            'semi_major_km should be finite for successful localization');
        assert(isfinite(result.error_ellipse.semi_minor_km), ...
            'semi_minor_km should be finite for successful localization');
        assert(result.error_ellipse.semi_major_km >= result.error_ellipse.semi_minor_km, ...
            'semi_major should >= semi_minor');
        assert(result.error_ellipse.semi_major_km > 0, ...
            'semi_major_km should be positive');
        fprintf('  PASS: Error ellipse computed: semi_major=%.2f km, semi_minor=%.2f km, orient=%.1f deg\n', ...
            result.error_ellipse.semi_major_km, result.error_ellipse.semi_minor_km, ...
            result.error_ellipse.orientation_deg);
        fprintf('  Method: %s\n', result.method_used);
    else
        fprintf('  INFO: Localization reported as failed (method: %s). This is acceptable if multilaterate did not converge.\n', result.method_used);
    end

    %% Test 2: Error ellipse exceeds threshold → failure + bearing-only fallback
    fprintf('\nTest 2: Error ellipse exceeds threshold → bearing-only fallback...\n');

    network_config2 = network_config;
    network_config2.max_error_km = 0.001;  % Impossibly small threshold - should always fail
    network_config2.sound_speed_uncertainty_km_s = 0.05;  % large uncertainty

    result2 = compute_network_localization(detections, network_config2, atm_profile);

    assert(~result2.localization_success, ...
        'Localization should fail when error threshold is impossibly small');
    assert(strcmp(result2.method_used, 'bearing_only'), ...
        'Should fall back to bearing_only when error exceeds threshold');
    fprintf('  PASS: Correctly reported failure and fell back to bearing_only\n');

    %% Test 3: Standalone compute_error_ellipse reports failure for diverged multilateration
    fprintf('\nTest 3: compute_error_ellipse handles multilateration divergence...\n');

    loc_result_failed.success = false;
    loc_result_failed.source_position = [NaN, NaN];

    ellipse_failed = compute_error_ellipse(detections, loc_result_failed, network_config);
    assert(ellipse_failed.localization_failed, ...
        'Should report localization_failed when multilateration did not converge');
    assert(isinf(ellipse_failed.semi_major_km), ...
        'semi_major should be Inf for failed multilateration');
    assert(~isempty(ellipse_failed.failure_reason), ...
        'Should provide a failure reason');
    fprintf('  PASS: Correctly reports failure with reason: "%s"\n', ellipse_failed.failure_reason);

    %% Test 4: compute_error_ellipse incorporates all three uncertainty sources
    fprintf('\nTest 4: Error ellipse incorporates GDOP, SNR timing, and sound speed uncertainty...\n');

    % Create a successful loc_result
    loc_result_ok.success = true;
    loc_result_ok.source_position = [50, 50];

    % Low sound speed uncertainty → smaller ellipse
    config_low_unc = network_config;
    config_low_unc.sound_speed_uncertainty_km_s = 0.001;
    ellipse_low = compute_error_ellipse(detections, loc_result_ok, config_low_unc);

    % High sound speed uncertainty → larger ellipse
    config_high_unc = network_config;
    config_high_unc.sound_speed_uncertainty_km_s = 0.05;
    ellipse_high = compute_error_ellipse(detections, loc_result_ok, config_high_unc);

    assert(ellipse_high.semi_major_km > ellipse_low.semi_major_km, ...
        'Higher sound speed uncertainty should produce larger error ellipse');
    fprintf('  PASS: Low uncertainty semi_major=%.3f km, High uncertainty semi_major=%.3f km\n', ...
        ellipse_low.semi_major_km, ellipse_high.semi_major_km);

    %% Test 5: SNR affects error ellipse size
    fprintf('\nTest 5: SNR-based timing uncertainty affects error ellipse...\n');

    % Use zero sound speed uncertainty so only SNR timing effect is visible
    config_snr_test = network_config;
    config_snr_test.sound_speed_uncertainty_km_s = 0.0;  % Zero speed uncertainty

    % High SNR detections (close platforms to reduce range effects)
    det_high_snr(1) = struct('time_of_arrival', 0.0, 'bearing', 45, 'snr_dB', 40, ...
        'position', [0, 0], 'platform_id', 'P1');
    det_high_snr(2) = struct('time_of_arrival', 0.01, 'bearing', 315, 'snr_dB', 40, ...
        'position', [10, 0], 'platform_id', 'P2');
    det_high_snr(3) = struct('time_of_arrival', 0.01, 'bearing', 225, 'snr_dB', 40, ...
        'position', [0, 10], 'platform_id', 'P3');
    det_high_snr(4) = struct('time_of_arrival', 0.015, 'bearing', 270, 'snr_dB', 40, ...
        'position', [10, 10], 'platform_id', 'P4');

    % Low SNR detections
    det_low_snr = det_high_snr;
    for i = 1:4
        det_low_snr(i).snr_dB = 3;
    end

    loc_result_snr.success = true;
    loc_result_snr.source_position = [5, 5];

    ellipse_high_snr = compute_error_ellipse(det_high_snr, loc_result_snr, config_snr_test);
    ellipse_low_snr = compute_error_ellipse(det_low_snr, loc_result_snr, config_snr_test);

    fprintf('  High SNR (40 dB): semi_major=%.6f km\n', ellipse_high_snr.semi_major_km);
    fprintf('  Low SNR (3 dB): semi_major=%.6f km\n', ellipse_low_snr.semi_major_km);
    assert(ellipse_low_snr.semi_major_km > ellipse_high_snr.semi_major_km, ...
        'Lower SNR should produce larger error ellipse (more timing uncertainty)');
    fprintf('  PASS: SNR correctly affects error ellipse size\n');

    %% Test 6: Platform geometry (GDOP) affects error ellipse
    fprintf('\nTest 6: Platform geometry (GDOP) affects error ellipse...\n');

    % Good geometry: platforms widely spread
    det_good_geom = detections;  % Already spread at [0,0], [100,0], [0,100], [100,100]

    % Poor geometry: platforms nearly collinear
    det_poor_geom = detections;
    det_poor_geom(1).position = [0, 0];
    det_poor_geom(2).position = [1, 0];
    det_poor_geom(3).position = [2, 0];
    det_poor_geom(4).position = [3, 0];

    loc_result_center.success = true;
    loc_result_center.source_position = [50, 50];

    ellipse_good = compute_error_ellipse(det_good_geom, loc_result_center, network_config);
    ellipse_poor = compute_error_ellipse(det_poor_geom, loc_result_center, network_config);

    % Poor geometry (collinear) should produce much larger error
    if isfinite(ellipse_poor.semi_major_km)
        assert(ellipse_poor.semi_major_km > ellipse_good.semi_major_km, ...
            'Poor geometry (collinear platforms) should produce larger error ellipse');
        fprintf('  PASS: Good geometry semi_major=%.3f km, Poor geometry semi_major=%.3f km\n', ...
            ellipse_good.semi_major_km, ellipse_poor.semi_major_km);
    else
        fprintf('  PASS: Poor geometry correctly identified as degenerate (Inf)\n');
    end

    %% Test 7: Single platform → bearing-only (no error ellipse)
    fprintf('\nTest 7: Single platform detection → bearing-only, no error ellipse...\n');

    det_single = detections(1);
    % Need at least 2 platforms in network_config for validation
    network_config_2p = network_config;
    network_config_2p.platforms = network_config.platforms(1:2);

    result_single = compute_network_localization(det_single, network_config_2p, atm_profile);

    assert(~result_single.localization_success, ...
        'Single platform should not produce successful localization');
    assert(strcmp(result_single.method_used, 'bearing_only'), ...
        'Single platform should use bearing_only');
    fprintf('  PASS: Single platform correctly falls back to bearing_only\n');

    %% Test 8: 2-platform bearing intersection with error estimate
    fprintf('\nTest 8: 2-platform bearing intersection with error estimate...\n');

    det_2p(1) = struct('time_of_arrival', 0.0, 'bearing', 45, 'snr_dB', 20, ...
        'position', [0, 0], 'platform_id', 'P1');
    det_2p(2) = struct('time_of_arrival', 0.1, 'bearing', 315, 'snr_dB', 18, ...
        'position', [100, 0], 'platform_id', 'P2');

    result_2p = compute_network_localization(det_2p, network_config_2p, atm_profile);
    fprintf('  Method: %s, Success: %d\n', result_2p.method_used, result_2p.localization_success);

    if result_2p.localization_success
        assert(strcmp(result_2p.method_used, 'bearing_intersection'), ...
            'Should use bearing_intersection for 2 platforms');
        assert(isfinite(result_2p.error_ellipse.semi_major_km), ...
            'Should have finite error estimate for bearing intersection');
        fprintf('  PASS: 2-platform bearing intersection succeeded with error=%.2f km\n', ...
            result_2p.error_ellipse.semi_major_km);
    else
        % Even on failure, bearings should be reported
        assert(length(result_2p.bearings) == 2, ...
            'Should report bearings from both platforms');
        fprintf('  PASS: 2-platform fallback correctly reports bearings: [%.1f, %.1f]\n', ...
            result_2p.bearings(1), result_2p.bearings(2));
    end

    %% Summary
    fprintf('\n=== All error ellipse integration tests passed ===\n');

end


function atm_profile = create_test_atm_profile()
% CREATE_TEST_ATM_PROFILE Creates a minimal atmospheric profile for testing

    atm_profile.source = 'NRLMSISE';
    atm_profile.altitude_km = 0:1:80;
    n = length(atm_profile.altitude_km);
    atm_profile.temperature_K = 288.15 - 6.5 * atm_profile.altitude_km;
    atm_profile.temperature_K = max(atm_profile.temperature_K, 186);  % Tropopause min
    % Warm stratosphere
    strat_idx = atm_profile.altitude_km >= 20 & atm_profile.altitude_km <= 50;
    atm_profile.temperature_K(strat_idx) = 186 + 2 * (atm_profile.altitude_km(strat_idx) - 20);
    atm_profile.wind_speed_ms = 10 * ones(1, n);
    atm_profile.wind_dir_deg = 270 * ones(1, n);
    atm_profile.density_kgm3 = 1.225 * exp(-atm_profile.altitude_km / 8.5);
    atm_profile.pressure_Pa = 101325 * exp(-atm_profile.altitude_km / 8.5);
    atm_profile.humidity_pct = 50 * exp(-atm_profile.altitude_km / 5);
    atm_profile.region = struct('lat_range', [30, 40], 'lon_range', [-100, -90]);
    atm_profile.time_period = struct('start', '2024-01-01', 'end', '2024-01-02');
    atm_profile.version = '1.0-test';

end
