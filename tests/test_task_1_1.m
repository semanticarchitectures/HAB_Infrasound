%% test_task_1_1.m - Verification tests for task 1.1
% Tests: directory structure, default_config, default_atmospheric_profile, validate_config
addpath('../config');

fprintf('=== Task 1.1 Verification Tests ===\n\n');
all_passed = true;

%% Test 1: Default config creates valid struct
fprintf('Test 1: default_config() returns valid struct... ');
config = default_config();
result = validate_config(config);
if result.valid
    fprintf('PASSED\n');
else
    fprintf('FAILED\n');
    all_passed = false;
    for i = 1:length(result.errors)
        fprintf('  Error: %s\n', result.errors{i});
    end
end

%% Test 2: Atmospheric profile has correct structure
fprintf('Test 2: default_atmospheric_profile() structure... ');
atm = default_atmospheric_profile();
atm_ok = isstruct(atm) && isfield(atm, 'source') && isfield(atm, 'altitude_km') ...
    && isfield(atm, 'temperature_K') && isfield(atm, 'wind_speed_ms') ...
    && isfield(atm, 'wind_dir_deg') && isfield(atm, 'density_kgm3') ...
    && isfield(atm, 'pressure_Pa') && isfield(atm, 'humidity_pct') ...
    && isfield(atm, 'region') && isfield(atm, 'time_period') && isfield(atm, 'version');
if atm_ok
    fprintf('PASSED\n');
else
    fprintf('FAILED - missing fields\n');
    all_passed = false;
end

%% Test 3: Atmospheric profile altitude range
fprintf('Test 3: Altitude range 0-80 km... ');
if min(atm.altitude_km) == 0 && max(atm.altitude_km) >= 80
    fprintf('PASSED\n');
else
    fprintf('FAILED\n');
    all_passed = false;
end

%% Test 4: Validate rejects empty struct
fprintf('Test 4: validate_config rejects empty struct... ');
result = validate_config(struct());
if ~result.valid && length(result.errors) > 0
    fprintf('PASSED (%d errors found)\n', length(result.errors));
else
    fprintf('FAILED\n');
    all_passed = false;
end

%% Test 5: Validate rejects non-struct input
fprintf('Test 5: validate_config rejects non-struct... ');
result = validate_config(42);
if ~result.valid
    fprintf('PASSED\n');
else
    fprintf('FAILED\n');
    all_passed = false;
end

%% Test 6: Validate catches invalid platform type
fprintf('Test 6: validate_config catches invalid platform type... ');
bad = default_config();
bad.platforms(1).type = 'invalid_type';
result = validate_config(bad);
if ~result.valid
    fprintf('PASSED\n');
else
    fprintf('FAILED\n');
    all_passed = false;
end

%% Test 7: Validate catches invalid sources field
fprintf('Test 7: validate_config catches non-struct sources... ');
bad = default_config();
bad.sources = 'not_a_struct';
result = validate_config(bad);
if ~result.valid
    fprintf('PASSED\n');
else
    fprintf('FAILED\n');
    all_passed = false;
end

%% Test 8: Config has all required top-level fields
fprintf('Test 8: default_config has all top-level fields... ');
required = {'sources', 'platforms', 'atmosphere', 'detection', 'network', ...
    'evaluation', 'output_dir', 'batch_id', 'random_seed', 'format_version'};
fields_ok = true;
for i = 1:length(required)
    if ~isfield(config, required{i})
        fields_ok = false;
        fprintf('\n  Missing: %s', required{i});
    end
end
if fields_ok
    fprintf('PASSED\n');
else
    fprintf('\nFAILED\n');
    all_passed = false;
end

%% Summary
fprintf('\n=== Summary ===\n');
if all_passed
    fprintf('All tests PASSED.\n');
else
    fprintf('Some tests FAILED.\n');
    exit(1);
end
