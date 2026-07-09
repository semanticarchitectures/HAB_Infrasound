%% test_platform_model.m - Consolidated unit tests for Platform Model
% Tests for Task 5.4: Integration tests for the full platform model via apply_platform_effects
% Requirements: 4.1-4.9
%
% Tests:
%   1. Pendulum noise frequency: PSD peak at configured pendulum_freq (0.22 Hz default)
%   2. Wind noise 1/f slope: linear regression of log(PSD) vs log(f) gives slope near -1
%   3. SWaP-C violation: payload_mass_kg > 2.4 -> error
%   4. SWaP-C violation: power_nominal_W > 4.5 -> error
%   5. Composite noise addition: pressure_with_noise = incident + platform_noise
%   6. Output struct fields: verify all required fields present
%   7. Position history: zero-pressure platform drifts with wind
%   8. Station-keeping: super-pressure stays within radius

function tests = test_platform_model
    tests = functiontests(localfunctions);
end

%% ========== Fixture: Create test atmospheric profile ==========
function atm_profile = createTestAtmProfile()
    % Simplified atmospheric profile for testing
    atm_profile.source = 'NRLMSISE';
    atm_profile.altitude_km = 0:1:80;
    A = length(atm_profile.altitude_km);

    % Temperature profile (ISA approximation)
    alt = atm_profile.altitude_km;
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
        else
            T(i) = 270.65;
        end
    end
    atm_profile.temperature_K = T;

    % Wind: moderate 15 m/s at stratospheric altitudes, blowing from west (270 deg)
    atm_profile.wind_speed_ms = 5 + 10 * exp(-((alt - 20) / 10).^2);
    atm_profile.wind_dir_deg = 270 * ones(1, A);

    % Pressure: barometric formula
    atm_profile.pressure_Pa = 101325 * exp(-alt / 7.4);

    % Density from ideal gas law
    R_air = 287.05;
    atm_profile.density_kgm3 = atm_profile.pressure_Pa ./ (R_air * T);

    % Humidity: negligible at altitude
    atm_profile.humidity_pct = max(0, 50 * exp(-alt / 3));

    atm_profile.region.lat_range = [-90, 90];
    atm_profile.region.lon_range = [-180, 180];
    atm_profile.time_period.start = datetime('2024-01-01');
    atm_profile.time_period.end = datetime('2024-01-01') + hours(6);
    atm_profile.version = '1.0-test';
end

%% ========== Fixture: Create test incident signal ==========
function incident = createTestIncidentSignal(duration, sample_rate)
    if nargin < 1, duration = 300; end
    if nargin < 2, sample_rate = 100; end

    N = round(duration * sample_rate);
    t = (0:(N-1)) / sample_rate;

    % Simple sinusoidal signal at 1 Hz with 0.1 Pa amplitude
    incident.pressure = 0.1 * sin(2 * pi * 1.0 * t);
    incident.time = t;
    incident.sample_rate = sample_rate;
end

%% ========== Fixture: Create default platform config ==========
function cfg = createDefaultPlatformConfig(platform_type)
    if nargin < 1, platform_type = 'zero_pressure'; end

    cfg.type = platform_type;
    cfg.altitude_km = 20;
    cfg.position = [100, 50];
    cfg.pendulum_freq = 0.22;
    cfg.pendulum_amp = 0.003;
    cfg.wind_noise_rms = 0.005;
    cfg.spin_freq = 0.05;
    cfg.spin_amp = 0.002;
    cfg.payload_mass_kg = 2.0;
    cfg.power_nominal_W = 4.0;
    cfg.power_peak_W = 15.0;

    if strcmp(platform_type, 'super_pressure')
        cfg.station_keep_radius_km = 20;
    end
end

%% ========== Test 1: Pendulum noise frequency peak ==========
function testPendulumNoiseFrequencyPeak(testCase)
    % Requirement 4.1: Pendulum motion noise at configured frequency
    % Verify PSD peak is at the configured pendulum_freq (0.22 Hz)
    duration = 600;  % Long duration for good frequency resolution
    sample_rate = 100;

    cfg = createDefaultPlatformConfig('zero_pressure');
    cfg.pendulum_freq = 0.22;
    cfg.pendulum_amp = 0.003;
    % Suppress other noise for clean spectral analysis
    cfg.wind_noise_rms = 0.0001;
    cfg.spin_amp = 0.0001;

    incident = createTestIncidentSignal(duration, sample_rate);
    atm_profile = createTestAtmProfile();

    output = apply_platform_effects(incident, cfg, atm_profile);

    % Compute PSD of platform noise
    noise = output.platform_noise;
    N = length(noise);
    fs = sample_rate;
    P_fft = fft(noise);
    psd = (abs(P_fft(1:floor(N/2)+1)).^2) / (fs * N);
    psd(2:end-1) = 2 * psd(2:end-1);
    f = (0:floor(N/2)) * (fs / N);

    % Find peak in the 0.1-0.5 Hz range (around pendulum frequency)
    band_mask = (f >= 0.1) & (f <= 0.5);
    psd_band = psd(band_mask);
    f_band = f(band_mask);
    [~, peak_idx] = max(psd_band);
    peak_freq = f_band(peak_idx);

    % PSD peak should be within 0.02 Hz of configured pendulum frequency
    verifyLessThanOrEqual(testCase, abs(peak_freq - cfg.pendulum_freq), 0.02, ...
        sprintf('Pendulum PSD peak at %.4f Hz, expected near %.4f Hz', peak_freq, cfg.pendulum_freq));
end

%% ========== Test 2: Wind noise 1/f spectral slope ==========
function testWindNoise1fSlope(testCase)
    % Requirement 4.2: Wind noise with 1/f (pink) spectral slope
    % Linear regression of log(PSD) vs log(f) should give slope near -1
    duration = 600;  % Long for good spectral resolution
    sample_rate = 100;

    cfg = createDefaultPlatformConfig('zero_pressure');
    cfg.wind_noise_rms = 0.005;
    % Suppress other noise sources to isolate wind noise
    cfg.pendulum_amp = 0;
    cfg.spin_amp = 0;

    incident = createTestIncidentSignal(duration, sample_rate);
    atm_profile = createTestAtmProfile();

    output = apply_platform_effects(incident, cfg, atm_profile);

    % Compute PSD of platform noise (which is only wind noise now)
    noise = output.platform_noise;
    fs = sample_rate;

    % Use Welch's method for smoother PSD estimate
    window_len = 4096;
    overlap = 2048;
    [psd_welch, f_welch] = pwelch(noise, window_len, overlap, window_len, fs);

    % Fit log-log slope in the 0.1-10 Hz range (well within 0.01-20 Hz band)
    fit_mask = (f_welch >= 0.1) & (f_welch <= 10.0);
    f_fit = f_welch(fit_mask);
    psd_fit = psd_welch(fit_mask);

    % Linear regression of log10(PSD) vs log10(f)
    log_f = log10(f_fit);
    log_psd = log10(psd_fit);
    p = polyfit(log_f, log_psd, 1);
    slope = p(1);

    % For 1/f noise, PSD ~ 1/f means slope should be approximately -1
    % Allow tolerance of +/- 0.4 given finite-length realization
    verifyLessThanOrEqual(testCase, abs(slope - (-1.0)), 0.4, ...
        sprintf('Wind noise PSD slope = %.3f, expected near -1.0 for 1/f noise', slope));
end

%% ========== Test 3: SWaP-C violation: payload mass exceeds 2.4 kg ==========
function testSwapCPayloadMassViolation(testCase)
    % Requirement 4.9: Reject if payload_mass_kg > 2.4
    cfg = createDefaultPlatformConfig('zero_pressure');
    cfg.payload_mass_kg = 2.5;  % Exceeds 2.4 kg limit

    incident = createTestIncidentSignal(60, 100);
    atm_profile = createTestAtmProfile();

    verifyError(testCase, ...
        @() apply_platform_effects(incident, cfg, atm_profile), ...
        'apply_platform_effects:constraintViolation');
end

%% ========== Test 4: SWaP-C violation: power_nominal_W exceeds 4.5 W ==========
function testSwapCPowerNominalViolation(testCase)
    % Requirement 4.4: Reject if power_nominal_W > 4.5
    cfg = createDefaultPlatformConfig('zero_pressure');
    cfg.power_nominal_W = 5.0;  % Exceeds 4.5 W limit

    incident = createTestIncidentSignal(60, 100);
    atm_profile = createTestAtmProfile();

    verifyError(testCase, ...
        @() apply_platform_effects(incident, cfg, atm_profile), ...
        'apply_platform_effects:constraintViolation');
end

%% ========== Test 5: Composite noise addition ==========
function testCompositeNoiseAddition(testCase)
    % Requirement 4.7: pressure_with_noise = incident + platform_noise
    duration = 60;
    sample_rate = 100;

    cfg = createDefaultPlatformConfig('zero_pressure');
    incident = createTestIncidentSignal(duration, sample_rate);
    atm_profile = createTestAtmProfile();

    output = apply_platform_effects(incident, cfg, atm_profile);

    % Verify: pressure_with_noise = incident.pressure + platform_noise
    expected = incident.pressure + output.platform_noise;
    verifyEqual(testCase, output.pressure_with_noise, expected, ...
        'AbsTol', 1e-15, ...
        'Composite noise should be additive: output = incident + noise');
end

%% ========== Test 6: Output struct has all required fields ==========
function testOutputStructFields(testCase)
    % Verify all required output fields per design spec
    cfg = createDefaultPlatformConfig('zero_pressure');
    incident = createTestIncidentSignal(60, 100);
    atm_profile = createTestAtmProfile();

    output = apply_platform_effects(incident, cfg, atm_profile);

    % Required fields per design document
    verifyTrue(testCase, isfield(output, 'pressure_with_noise'), ...
        'Missing field: pressure_with_noise');
    verifyTrue(testCase, isfield(output, 'platform_noise'), ...
        'Missing field: platform_noise');
    verifyTrue(testCase, isfield(output, 'time'), ...
        'Missing field: time');
    verifyTrue(testCase, isfield(output, 'position_history'), ...
        'Missing field: position_history');

    % Verify dimensions
    N = length(incident.pressure);
    verifyEqual(testCase, length(output.pressure_with_noise), N);
    verifyEqual(testCase, length(output.platform_noise), N);
    verifyEqual(testCase, length(output.time), N);
    verifyTrue(testCase, size(output.position_history, 2) == 2, ...
        'position_history should have 2 columns (x, y)');
end

%% ========== Test 7: Zero-pressure platform drifts with wind ==========
function testZeroPressureDrift(testCase)
    % Requirement 4.5: Zero-pressure passive drift from wind
    duration = 600;  % 10 minutes
    sample_rate = 100;

    cfg = createDefaultPlatformConfig('zero_pressure');
    cfg.position = [0, 0];
    cfg.altitude_km = 20;

    incident = createTestIncidentSignal(duration, sample_rate);
    atm_profile = createTestAtmProfile();

    output = apply_platform_effects(incident, cfg, atm_profile);

    % With non-zero wind, the platform should have drifted from its start
    final_pos = output.position_history(end, :);
    initial_pos = output.position_history(1, :);
    displacement = sqrt(sum((final_pos - initial_pos).^2));

    % Wind at 20 km is non-zero in our test profile, so displacement should be > 0
    verifyGreaterThan(testCase, displacement, 0, ...
        'Zero-pressure platform should drift with wind');

    % Verify drift is non-trivial (platform actually moved significantly)
    % With wind ~15 m/s over 600 seconds, expect several km of displacement
    verifyGreaterThan(testCase, displacement, 1.0, ...
        'Platform should drift more than 1 km over 10 minutes with stratospheric wind');
end

%% ========== Test 8: Super-pressure station-keeping within radius ==========
function testSuperPressureStationKeeping(testCase)
    % Requirement 4.6: Super-pressure stays within configured radius
    duration = 3600;  % 1 hour for meaningful drift attempt
    sample_rate = 100;

    cfg = createDefaultPlatformConfig('super_pressure');
    cfg.position = [100, 50];
    cfg.altitude_km = 20;
    cfg.station_keep_radius_km = 20;

    incident = createTestIncidentSignal(duration, sample_rate);
    atm_profile = createTestAtmProfile();

    output = apply_platform_effects(incident, cfg, atm_profile);

    % Compute displacement from initial position at every trajectory point
    initial_pos = cfg.position;
    displacements = sqrt((output.position_history(:,1) - initial_pos(1)).^2 + ...
                         (output.position_history(:,2) - initial_pos(2)).^2);

    % All displacements should be within station-keeping radius (with floating-point tolerance)
    max_displacement = max(displacements);
    verifyLessThanOrEqual(testCase, max_displacement, cfg.station_keep_radius_km + 1e-10, ...
        sprintf('Max displacement %.3f km exceeds station-keeping radius %.1f km', ...
            max_displacement, cfg.station_keep_radius_km));
end
