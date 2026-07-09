function propagated = propagate_signal(waveform, prop_config, atm_profile)
% PROPAGATE_SIGNAL Computes transmission loss and time delay for source-to-receiver path.
%
% Top-level propagation dispatcher that selects ray-trace or parabolic equation
% method based on signal frequency content. Supports 'auto' mode which analyzes
% the signal's PSD to determine the dominant frequency regime and selects the
% appropriate method accordingly. If the signal spans both sides of the 0.5 Hz
% crossover, both methods are used and crossover information is recorded.
%
% Physics:
%   - Frequency > 0.5 Hz: ray-trace (eikonal approximation) — rapid long-range,
%     shadow/caustic zone prediction (NCPA Ray Tracer / GeoAc style)
%   - Frequency < 0.5 Hz: parabolic equation (PE) — diffraction, waveguide
%     leakage, sub-audible propagation (NCPA PE / infraGA style)
%   - Crossover at 0.5 Hz: both methods evaluated, discontinuity recorded
%
% Input:
%   waveform      - struct from generate_source with:
%     .pressure       - [1 x N] double, Pascals
%     .time           - [1 x N] double, seconds
%     .sample_rate    - scalar Hz
%   prop_config   - struct:
%     .source_pos       - [lat, lon, alt] or [x, y, alt] in km
%     .receiver_pos     - [lat, lon, alt] or [x, y, alt] in km
%     .method           - 'ray_trace'|'parabolic_equation'|'auto' (auto selects by frequency)
%     .reference_range  - scalar km (default 1)
%   atm_profile   - struct (Atmospheric_Profile) with:
%     .altitude_km   - [1 x A] double, 0 to >=80 km
%     .temperature_K - [1 x A] double
%     .wind_speed_ms - [1 x A] double
%     .wind_dir_deg  - [1 x A] double
%     .density_kgm3  - [1 x A] double
%     .pressure_Pa   - [1 x A] double
%     .humidity_pct  - [1 x A] double
%
% Output:
%   propagated (struct):
%     .pressure             - [1 x N] double, Pascals (attenuated)
%     .time                 - [1 x N] double, seconds (shifted by time-of-flight)
%     .time_of_flight       - scalar seconds
%     .transmission_loss_dB - scalar dB
%     .arrival_azimuth      - scalar degrees (0-360)
%     .arrival_elevation    - scalar degrees
%     .slant_range          - scalar km
%     .method_used          - string ('ray_trace'|'parabolic_equation'|'auto_ray_trace'|'auto_pe'|'auto_both')
%     .shadow_zones         - struct array of range-azimuth intervals
%     .caustic_zones        - struct array of range-azimuth intervals
%     .crossover_info       - struct (if 'auto' mode used both methods):
%       .crossover_frequency_Hz - scalar (0.5 Hz)
%       .max_discontinuity_dB   - scalar, max TL difference at crossover
%
% Requirements: 2.9, 2.10
%
% See also: propagate_ray_trace, propagate_parabolic_eq, compute_time_of_flight,
%           compute_attenuation, identify_zones

    %% Input validation
    if nargin < 3
        error('propagate_signal:invalidInput', ...
            'waveform, prop_config, and atm_profile are required.');
    end

    % Validate waveform struct
    if ~isstruct(waveform)
        error('propagate_signal:invalidInput', 'waveform must be a struct.');
    end
    required_waveform_fields = {'pressure', 'time', 'sample_rate'};
    for i = 1:length(required_waveform_fields)
        if ~isfield(waveform, required_waveform_fields{i})
            error('propagate_signal:invalidInput', ...
                'waveform is missing required field: %s', required_waveform_fields{i});
        end
    end

    % Validate prop_config struct
    if ~isstruct(prop_config)
        error('propagate_signal:invalidInput', 'prop_config must be a struct.');
    end
    if ~isfield(prop_config, 'source_pos') || ~isfield(prop_config, 'receiver_pos')
        error('propagate_signal:invalidInput', ...
            'prop_config must contain source_pos and receiver_pos fields.');
    end
    if ~isnumeric(prop_config.source_pos) || numel(prop_config.source_pos) ~= 3
        error('propagate_signal:invalidInput', ...
            'prop_config.source_pos must be a 3-element vector [x, y, alt] in km.');
    end
    if ~isnumeric(prop_config.receiver_pos) || numel(prop_config.receiver_pos) ~= 3
        error('propagate_signal:invalidInput', ...
            'prop_config.receiver_pos must be a 3-element vector [x, y, alt] in km.');
    end

    % Set defaults for optional prop_config fields
    if ~isfield(prop_config, 'method')
        prop_config.method = 'auto';
    end
    if ~isfield(prop_config, 'reference_range')
        prop_config.reference_range = 1.0;
    end

    % Validate method selection
    valid_methods = {'ray_trace', 'parabolic_equation', 'auto'};
    if ~ismember(prop_config.method, valid_methods)
        error('propagate_signal:invalidMethod', ...
            'prop_config.method must be ''ray_trace'', ''parabolic_equation'', or ''auto''. Got: %s', ...
            prop_config.method);
    end

    % Validate propagation range (1 km to 4000 km)
    dx = prop_config.receiver_pos(1) - prop_config.source_pos(1);
    dy = prop_config.receiver_pos(2) - prop_config.source_pos(2);
    horizontal_range_km = sqrt(dx^2 + dy^2);
    dz = prop_config.receiver_pos(3) - prop_config.source_pos(3);
    slant_range_km = sqrt(dx^2 + dy^2 + dz^2);

    if slant_range_km < 1.0
        warning('propagate_signal:shortRange', ...
            'Propagation range (%.3f km) is less than 1 km minimum. Proceeding with minimal loss.', ...
            slant_range_km);
    end
    if horizontal_range_km > 4000
        error('propagate_signal:rangeExceeded', ...
            'Propagation range (%.1f km) exceeds supported maximum of 4000 km.', ...
            horizontal_range_km);
    end

    % Validate atmospheric profile
    if ~isstruct(atm_profile)
        error('propagate_signal:invalidInput', 'atm_profile must be a struct.');
    end

    %% Build config struct for sub-functions
    ray_config.reference_range_km = prop_config.reference_range;
    pe_config.reference_range_km = prop_config.reference_range;

    %% Determine propagation method
    crossover_freq_Hz = 0.5;  % Hz — crossover between ray-trace and PE
    crossover_info = [];

    switch prop_config.method
        case 'ray_trace'
            % Direct ray-trace call
            prop_result = propagate_ray_trace(prop_config.source_pos, ...
                prop_config.receiver_pos, atm_profile, ray_config);
            method_used = 'ray_trace';

        case 'parabolic_equation'
            % Direct PE call
            dominant_freq = estimate_dominant_frequency(waveform);
            pe_config.frequency_Hz = dominant_freq;
            prop_result = propagate_parabolic_eq(prop_config.source_pos, ...
                prop_config.receiver_pos, atm_profile, pe_config);
            method_used = 'parabolic_equation';

        case 'auto'
            % Analyze signal frequency content to select method
            [dominant_freq, freq_regime] = analyze_frequency_content( ...
                waveform, crossover_freq_Hz);

            switch freq_regime
                case 'high'
                    % Dominant frequency > 0.5 Hz: use ray-trace
                    prop_result = propagate_ray_trace(prop_config.source_pos, ...
                        prop_config.receiver_pos, atm_profile, ray_config);
                    method_used = 'auto_ray_trace';

                case 'low'
                    % Dominant frequency < 0.5 Hz: use PE
                    pe_config.frequency_Hz = dominant_freq;
                    prop_result = propagate_parabolic_eq(prop_config.source_pos, ...
                        prop_config.receiver_pos, atm_profile, pe_config);
                    method_used = 'auto_pe';

                case 'both'
                    % Signal spans both sides of crossover: use BOTH methods
                    % and record crossover information
                    [prop_result, crossover_info] = run_both_methods( ...
                        prop_config, atm_profile, ray_config, pe_config, ...
                        crossover_freq_Hz, dominant_freq);
                    method_used = 'auto_both';
            end
    end

    %% Compute time of flight
    tof_result = compute_time_of_flight(prop_config.source_pos, ...
        prop_config.receiver_pos, atm_profile);
    time_of_flight = tof_result.time_seconds;

    %% Get transmission loss from propagation result
    transmission_loss_dB = prop_result.transmission_loss_dB;

    %% Apply transmission loss to attenuate the waveform pressure
    % Convert dB loss to linear amplitude factor
    % TL in dB is positive for loss, so attenuated pressure = original * 10^(-TL/20)
    attenuation_factor = 10^(-transmission_loss_dB / 20);
    attenuated_pressure = waveform.pressure * attenuation_factor;

    %% Shift time vector by time-of-flight
    shifted_time = waveform.time + time_of_flight;

    %% Identify shadow and caustic zones
    zone_config.max_range_km = min(horizontal_range_km * 1.5, 4000);
    zone_config.receiver_altitude_km = prop_config.receiver_pos(3);
    zones = identify_zones(prop_config.source_pos, atm_profile, zone_config);

    %% Assemble output struct
    propagated.pressure = attenuated_pressure;
    propagated.time = shifted_time;
    propagated.time_of_flight = time_of_flight;
    propagated.transmission_loss_dB = transmission_loss_dB;
    propagated.arrival_azimuth = prop_result.arrival_azimuth_deg;
    propagated.arrival_elevation = prop_result.arrival_elevation_deg;
    propagated.slant_range = prop_result.slant_range_km;
    propagated.method_used = method_used;
    propagated.shadow_zones = zones.shadow_zones;
    propagated.caustic_zones = zones.caustic_zones;

    % Include crossover info if both methods were used
    if ~isempty(crossover_info)
        propagated.crossover_info = crossover_info;
    end

end


%% ====================== Local Functions ======================

function dominant_freq = estimate_dominant_frequency(waveform)
% ESTIMATE_DOMINANT_FREQUENCY Computes the dominant frequency from a waveform PSD.
%
% Uses FFT-based power spectral density to find the frequency with maximum power.

    pressure = waveform.pressure;
    fs = waveform.sample_rate;
    N = length(pressure);

    % Compute single-sided power spectrum
    Y = fft(pressure);
    P2 = abs(Y / N).^2;
    P1 = P2(1:floor(N/2) + 1);
    P1(2:end-1) = 2 * P1(2:end-1);

    % Frequency vector
    f = fs * (0:floor(N/2)) / N;

    % Exclude DC component
    P1(1) = 0;

    % Find peak frequency
    [~, max_idx] = max(P1);
    dominant_freq = f(max_idx);

    % Ensure minimum frequency resolution
    if dominant_freq == 0
        dominant_freq = fs / N;  % Minimum resolvable frequency
    end

end


function [dominant_freq, regime] = analyze_frequency_content(waveform, crossover_freq)
% ANALYZE_FREQUENCY_CONTENT Determines whether signal is high-freq, low-freq, or spans both.
%
% Computes the PSD and evaluates power distribution relative to the crossover
% frequency (0.5 Hz). Returns 'high', 'low', or 'both' depending on where
% the signal energy is concentrated.
%
% Decision logic:
%   - If >80% of power is above crossover: 'high' (ray-trace)
%   - If >80% of power is below crossover: 'low' (PE)
%   - Otherwise: 'both' (use both methods)

    pressure = waveform.pressure;
    fs = waveform.sample_rate;
    N = length(pressure);

    % Compute single-sided power spectrum
    Y = fft(pressure);
    P2 = abs(Y / N).^2;
    P1 = P2(1:floor(N/2) + 1);
    P1(2:end-1) = 2 * P1(2:end-1);

    % Frequency vector
    f = fs * (0:floor(N/2)) / N;

    % Exclude DC
    P1(1) = 0;

    % Total power (excluding DC)
    total_power = sum(P1);

    if total_power == 0
        % No signal power — default to ray-trace
        dominant_freq = crossover_freq;
        regime = 'high';
        return;
    end

    % Power below crossover frequency
    low_mask = f < crossover_freq & f > 0;
    power_low = sum(P1(low_mask));

    % Power above crossover frequency
    high_mask = f >= crossover_freq;
    power_high = sum(P1(high_mask));

    % Fraction of power in each regime
    frac_low = power_low / total_power;
    frac_high = power_high / total_power;

    % Find dominant (peak power) frequency
    [~, max_idx] = max(P1);
    dominant_freq = f(max_idx);
    if dominant_freq == 0
        dominant_freq = fs / N;
    end

    % Classification threshold
    threshold = 0.80;

    if frac_high >= threshold
        regime = 'high';
    elseif frac_low >= threshold
        regime = 'low';
    else
        regime = 'both';
    end

end


function [prop_result, crossover_info] = run_both_methods(prop_config, atm_profile, ...
    ray_config, pe_config, crossover_freq_Hz, dominant_freq)
% RUN_BOTH_METHODS Runs both ray-trace and PE, computes crossover discontinuity.
%
% When the signal spans both frequency regimes, both methods are evaluated.
% The method with more signal power in its regime is used as the primary result,
% and the discontinuity at the crossover frequency is recorded.
%
% Requirements: 2.9

    % Run ray-trace method
    ray_result = propagate_ray_trace(prop_config.source_pos, ...
        prop_config.receiver_pos, atm_profile, ray_config);

    % Run PE method at the crossover frequency
    pe_config.frequency_Hz = crossover_freq_Hz;
    pe_result = propagate_parabolic_eq(prop_config.source_pos, ...
        prop_config.receiver_pos, atm_profile, pe_config);

    % Compute maximum discontinuity between methods at crossover
    max_discontinuity_dB = abs(ray_result.transmission_loss_dB - ...
        pe_result.transmission_loss_dB);

    % Record crossover information
    crossover_info.crossover_frequency_Hz = crossover_freq_Hz;
    crossover_info.max_discontinuity_dB = max_discontinuity_dB;

    % Select primary result: use the method whose frequency regime contains
    % more of the signal power. If dominant frequency is above crossover,
    % use ray-trace as primary; otherwise use PE.
    if dominant_freq >= crossover_freq_Hz
        prop_result = ray_result;
    else
        prop_result = pe_result;
    end

end
