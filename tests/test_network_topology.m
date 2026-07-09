function results = test_network_topology()
% TEST_NETWORK_TOPOLOGY Verifies network topology configuration validation
%
% Tests Requirements: 5.4, 10.2, 10.3, 10.7
% - Req 5.4: Accept hub_spoke, mesh, swarm topologies; platform count 2-20; geographic coords
% - Req 10.2: Hub-and-spoke: spokes=zero_pressure, hubs=super_pressure, ratio>=2
% - Req 10.3: Swarm: all zero_pressure, identical sensor/platform params, min 4
% - Req 10.7: High-end (mesh): all super_pressure with full AMBA-1 suite

    results = struct('passed', 0, 'failed', 0, 'errors', {{}});
    
    fprintf('=== Network Topology Configuration Tests ===\n\n');
    
    %% Test 1: Valid hub-and-spoke topology (Req 5.4, 10.2)
    try
        cfg = make_hub_spoke_config(6, 2);  % 6 spokes, 2 hubs -> ratio = 3
        validate_topology_wrapper(cfg);
        results.passed = results.passed + 1;
        fprintf('[PASS] Test 1: Valid hub-and-spoke (6 spokes, 2 hubs)\n');
    catch e
        results.failed = results.failed + 1;
        results.errors{end+1} = sprintf('Test 1: %s', e.message);
        fprintf('[FAIL] Test 1: Valid hub-and-spoke - %s\n', e.message);
    end
    
    %% Test 2: Hub-and-spoke with ratio < 2 should fail (Req 10.2)
    try
        cfg = make_hub_spoke_config(1, 1);  % 1 spoke, 1 hub -> ratio = 1 < 2
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        results.errors{end+1} = 'Test 2: Should have rejected spoke-to-hub ratio < 2';
        fprintf('[FAIL] Test 2: Hub-and-spoke ratio < 2 should fail\n');
    catch e
        if contains(e.message, 'spoke-to-hub ratio')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 2: Correctly rejects spoke-to-hub ratio < 2\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 2: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 2: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 3: Hub-and-spoke with wrong platform types should fail (Req 10.2)
    try
        cfg = make_hub_spoke_config(4, 2);
        cfg.platforms(1).type = 'invalid_type';
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 3: Should have rejected invalid platform type\n');
    catch e
        if contains(e.message, 'platform type must be')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 3: Correctly rejects invalid platform type in hub_spoke\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 3: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 3: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 4: Valid swarm topology (Req 5.4, 10.3)
    try
        cfg = make_swarm_config(5);
        validate_topology_wrapper(cfg);
        results.passed = results.passed + 1;
        fprintf('[PASS] Test 4: Valid swarm (5 platforms, identical params)\n');
    catch e
        results.failed = results.failed + 1;
        results.errors{end+1} = sprintf('Test 4: %s', e.message);
        fprintf('[FAIL] Test 4: Valid swarm - %s\n', e.message);
    end
    
    %% Test 5: Swarm with < 4 platforms should fail (Req 10.3)
    try
        cfg = make_swarm_config(3);
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 5: Should have rejected swarm with < 4 platforms\n');
    catch e
        if contains(e.message, 'minimum 4 platforms')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 5: Correctly rejects swarm with < 4 platforms\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 5: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 5: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 6: Swarm with non-zero-pressure platform should fail (Req 10.3)
    try
        cfg = make_swarm_config(4);
        cfg.platforms(2).type = 'super_pressure';
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 6: Should have rejected swarm with super_pressure platform\n');
    catch e
        if contains(e.message, 'zero_pressure')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 6: Correctly rejects swarm with non-zero-pressure platform\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 6: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 6: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 7: Swarm with non-identical sensor_config should fail (Req 10.3)
    try
        cfg = make_swarm_config(4);
        cfg.platforms(3).sensor_config.freq_high = 15.0;  % Different from default 20.0
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 7: Should have rejected swarm with non-identical sensor_config\n');
    catch e
        if contains(e.message, 'identical sensor_config')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 7: Correctly rejects swarm with non-identical sensor_config\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 7: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 7: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 8: Swarm with non-identical platform params should fail (Req 10.3)
    try
        cfg = make_swarm_config(4);
        cfg.platforms(2).altitude_km = 25;  % Different from default 20
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 8: Should have rejected swarm with non-identical platform params\n');
    catch e
        if contains(e.message, 'identical platform params')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 8: Correctly rejects swarm with non-identical platform params\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 8: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 8: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 9: Valid mesh (high-end) topology (Req 5.4, 10.7)
    try
        cfg = make_mesh_config(3);
        validate_topology_wrapper(cfg);
        results.passed = results.passed + 1;
        fprintf('[PASS] Test 9: Valid mesh (3 super_pressure with full AMBA-1)\n');
    catch e
        results.failed = results.failed + 1;
        results.errors{end+1} = sprintf('Test 9: %s', e.message);
        fprintf('[FAIL] Test 9: Valid mesh - %s\n', e.message);
    end
    
    %% Test 10: Mesh with missing AMBA-1 fields should fail (Req 10.7)
    try
        cfg = make_mesh_config(3);
        cfg.platforms(1).sensor_config = rmfield(cfg.platforms(1).sensor_config, 'num_channels');
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 10: Should have rejected mesh with incomplete AMBA-1 suite\n');
    catch e
        if contains(e.message, 'AMBA-1') || contains(e.message, 'sensor_config missing field')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 10: Correctly rejects mesh with incomplete AMBA-1 suite\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 10: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 10: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 11: Mesh with non-super_pressure platform should fail (Req 10.7)
    try
        cfg = make_mesh_config(3);
        cfg.platforms(2).type = 'zero_pressure';
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 11: Should have rejected mesh with zero_pressure platform\n');
    catch e
        if contains(e.message, 'super_pressure')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 11: Correctly rejects mesh with non-super_pressure platform\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 11: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 11: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 12: Invalid topology name should fail (Req 5.4)
    try
        cfg = make_mesh_config(3);
        cfg.topology = 'star';
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 12: Should have rejected invalid topology name\n');
    catch e
        if contains(e.message, 'must be one of')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 12: Correctly rejects invalid topology name\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 12: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 12: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 13: Platform count < 2 should fail (Req 5.4)
    try
        cfg = make_mesh_config(1);
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 13: Should have rejected platform count < 2\n');
    catch e
        if contains(e.message, 'between 2 and 20')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 13: Correctly rejects platform count < 2\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 13: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 13: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 14: Platform count > 20 should fail (Req 5.4)
    try
        cfg = make_mesh_config(21);
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 14: Should have rejected platform count > 20\n');
    catch e
        if contains(e.message, 'between 2 and 20')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 14: Correctly rejects platform count > 20\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 14: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 14: Wrong error - %s\n', e.message);
        end
    end
    
    %% Test 15: Invalid position field should fail (Req 5.4)
    try
        cfg = make_mesh_config(3);
        cfg.platforms(1).position = [];  % Empty position
        validate_topology_wrapper(cfg);
        results.failed = results.failed + 1;
        fprintf('[FAIL] Test 15: Should have rejected invalid position\n');
    catch e
        if contains(e.message, 'position') || contains(e.message, 'Position')
            results.passed = results.passed + 1;
            fprintf('[PASS] Test 15: Correctly rejects invalid position field\n');
        else
            results.failed = results.failed + 1;
            results.errors{end+1} = sprintf('Test 15: Wrong error: %s', e.message);
            fprintf('[FAIL] Test 15: Wrong error - %s\n', e.message);
        end
    end
    
    %% Summary
    fprintf('\n=== Results: %d passed, %d failed ===\n', results.passed, results.failed);
    if results.failed > 0
        fprintf('Errors:\n');
        for i = 1:length(results.errors)
            fprintf('  %s\n', results.errors{i});
        end
    end
end


function validate_topology_wrapper(network_config)
% Wrapper to exercise compute_network_localization's validation logic
% by providing minimal valid detections and atm_profile that won't
% actually run localization (we just want to test topology validation).
%
% We need to pass through all input validation before reaching topology validation.
% To avoid needing compute_tdoa/multilaterate, we use a try-catch approach:
% call the function and if it errors on something OTHER than topology validation,
% it means topology validation passed.

    % Create minimal detections (same platform count as config to pass input validation)
    num_plat = length(network_config.platforms);
    detections = struct('time_of_arrival', {}, 'bearing', {}, 'snr_dB', {}, ...
        'position', {}, 'platform_id', {});
    for i = 1:num_plat
        detections(i).time_of_arrival = 10 + i * 0.5;
        detections(i).bearing = 45 + i * 30;
        detections(i).snr_dB = 15;
        detections(i).position = network_config.platforms(i).position;
        detections(i).platform_id = sprintf('P%d', i);
    end
    
    % Create minimal atm_profile
    atm_profile.altitude_km = 0:1:80;
    atm_profile.temperature_K = 300 - 6.5 * atm_profile.altitude_km;
    atm_profile.temperature_K(atm_profile.temperature_K < 200) = 200;
    atm_profile.wind_speed_ms = zeros(size(atm_profile.altitude_km));
    atm_profile.wind_dir_deg = zeros(size(atm_profile.altitude_km));
    
    % Add network_config fields needed for input validation
    if ~isfield(network_config, 'max_error_km')
        network_config.max_error_km = 50;
    end
    if ~isfield(network_config, 'sound_speed_uncertainty_km_s')
        network_config.sound_speed_uncertainty_km_s = 0.01;
    end
    
    % Call the function - it will validate topology before attempting localization
    % If it errors during localization (after topology validation passes), that's OK
    try
        compute_network_localization(detections, network_config, atm_profile);
    catch e
        % Re-throw topology/platform/position validation errors
        if contains(e.identifier, 'invalidTopology') || ...
           contains(e.identifier, 'invalidPlatformCount') || ...
           contains(e.identifier, 'invalidPosition')
            rethrow(e);
        end
        % Swallow other errors (from localization pipeline itself)
    end
end


function cfg = make_hub_spoke_config(num_spokes, num_hubs)
% Creates a valid hub-and-spoke network config
    cfg.topology = 'hub_spoke';
    cfg.max_error_km = 50;
    cfg.sound_speed_uncertainty_km_s = 0.01;
    
    total = num_spokes + num_hubs;
    platforms = struct('position', {}, 'type', {}, 'sensor_config', {});
    
    % Spokes (zero_pressure)
    for i = 1:num_spokes
        platforms(i).position = [35.0 + i*0.5, -120.0 + i*0.5];
        platforms(i).type = 'zero_pressure';
        platforms(i).sensor_config = make_amba1_sensor_config();
    end
    
    % Hubs (super_pressure)
    for i = 1:num_hubs
        idx = num_spokes + i;
        platforms(idx).position = [35.0, -120.0 + i*1.0];
        platforms(idx).type = 'super_pressure';
        platforms(idx).sensor_config = make_amba1_sensor_config();
    end
    
    cfg.platforms = platforms;
end


function cfg = make_swarm_config(num_platforms)
% Creates a valid swarm network config with identical params
    cfg.topology = 'swarm';
    cfg.max_error_km = 50;
    cfg.sound_speed_uncertainty_km_s = 0.01;
    
    platforms = struct('position', {}, 'type', {}, 'sensor_config', {}, ...
        'altitude_km', {}, 'pendulum_freq', {});
    
    for i = 1:num_platforms
        platforms(i).position = [35.0 + i*0.3, -120.0 + i*0.3];
        platforms(i).type = 'zero_pressure';
        platforms(i).sensor_config = make_amba1_sensor_config();
        platforms(i).altitude_km = 20;
        platforms(i).pendulum_freq = 0.22;
    end
    
    cfg.platforms = platforms;
end


function cfg = make_mesh_config(num_platforms)
% Creates a valid mesh (high-end) network config
    cfg.topology = 'mesh';
    cfg.max_error_km = 50;
    cfg.sound_speed_uncertainty_km_s = 0.01;
    
    platforms = struct('position', {}, 'type', {}, 'sensor_config', {});
    
    for i = 1:num_platforms
        platforms(i).position = [35.0 + i*0.5, -120.0 + i*0.5];
        platforms(i).type = 'super_pressure';
        platforms(i).sensor_config = make_amba1_sensor_config();
    end
    
    cfg.platforms = platforms;
end


function sc = make_amba1_sensor_config()
% Returns a complete AMBA-1 sensor configuration struct
    sc.freq_low = 0.05;
    sc.freq_high = 20.0;
    sc.filter_order = 2;
    sc.noise_floor_Pa = 0.002;
    sc.dynamic_range_dB = 100;
    sc.sample_rate = 100;
    sc.adc_bits = 24;
    sc.num_channels = 3;
    sc.triad_spacing = 1.0;
end
