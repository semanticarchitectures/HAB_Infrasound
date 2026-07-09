function duct_result = model_stratospheric_duct(source_pos, receiver_pos, atm_profile, config)
% MODEL_STRATOSPHERIC_DUCT Models ducted propagation in the stratospheric waveguide.
%
% The stratospheric duct forms when the effective sound speed at altitude
% exceeds the ground-level value, trapping acoustic energy between turning
% heights. Duct-captured rays undergo cylindrical spreading (10*log10(r))
% rather than spherical spreading (20*log10(r)), providing at least 10 dB
% of transmission loss advantage at long ranges.
%
% Physics:
%   - Effective sound speed: c_eff(z) = c(z) + wind_component(z)
%   - Duct exists where c_eff has a local maximum within 15-30 km band
%   - Duct-captured rays bounce between turning heights within the duct
%   - Ducted TL: TL_duct = 10*log10(r/r_ref)  (cylindrical spreading)
%   - Free-field TL: TL_free = 20*log10(r/r_ref) (spherical spreading)
%   - Duct advantage: TL_free - TL_duct >= 10 dB
%
% Input:
%   source_pos    - [x, y, alt] in km (source in 15-30 km band)
%   receiver_pos  - [x, y, alt] in km (receiver in 15-30 km band)
%   atm_profile   - struct (Atmospheric_Profile) with fields:
%                   .altitude_km, .temperature_K, .wind_speed_ms, .wind_dir_deg
%   config (optional):
%     .reference_range_km       - reference range for TL computation (default 1)
%     .duct_altitude_range_km   - [lower, upper] of duct band (default [15, 30])
%
% Output:
%   duct_result (struct):
%     .is_ducted              - logical (true if path is duct-captured)
%     .ducted_TL_dB           - transmission loss for ducted path (dB)
%     .free_field_TL_dB       - free-field geometric spreading TL at same range (dB)
%     .duct_advantage_dB      - free_field_TL - ducted_TL (must be >= 10 dB)
%     .duct_altitude_range_km - [lower, upper] of identified duct
%     .method                 - 'stratospheric_duct'
%
% Reference: Stratospheric ducting via effective sound speed gradients
% Model: Cylindrical spreading for duct-captured propagation
%
% Requirements: 2.8

    % Validate inputs
    if nargin < 3
        error('model_stratospheric_duct:invalidInput', ...
            'source_pos, receiver_pos, and atm_profile are required.');
    end

    if ~isnumeric(source_pos) || numel(source_pos) ~= 3
        error('model_stratospheric_duct:invalidInput', ...
            'source_pos must be [x, y, alt] in km.');
    end

    if ~isnumeric(receiver_pos) || numel(receiver_pos) ~= 3
        error('model_stratospheric_duct:invalidInput', ...
            'receiver_pos must be [x, y, alt] in km.');
    end

    % Apply default configuration
    if nargin < 4 || isempty(config)
        config = struct();
    end

    if ~isfield(config, 'reference_range_km')
        config.reference_range_km = 1;
    end
    if ~isfield(config, 'duct_altitude_range_km')
        config.duct_altitude_range_km = [15, 30];
    end

    % Extract parameters
    ref_range = config.reference_range_km;
    duct_band = config.duct_altitude_range_km;
    source_alt = source_pos(3);
    receiver_alt = receiver_pos(3);

    % Compute horizontal range between source and receiver
    dx = receiver_pos(1) - source_pos(1);
    dy = receiver_pos(2) - source_pos(2);
    horizontal_range = sqrt(dx^2 + dy^2);

    % Compute propagation azimuth (source to receiver direction)
    azimuth_deg = atan2d(dx, dy);  % degrees from north
    if azimuth_deg < 0
        azimuth_deg = azimuth_deg + 360;
    end

    % Extract atmospheric profile data
    alt_grid = atm_profile.altitude_km;
    temp_grid = atm_profile.temperature_K;
    wind_speed = atm_profile.wind_speed_ms;
    wind_dir = atm_profile.wind_dir_deg;

    % Compute sound speed from temperature: c = sqrt(gamma * R * T)
    gamma = 1.4;
    R_air = 287.05;  % J/(kg*K)
    c_sound = sqrt(gamma * R_air * temp_grid);  % m/s

    % Compute wind component along propagation direction
    wind_component = wind_speed .* cosd(wind_dir - azimuth_deg);

    % Effective sound speed: c_eff(z) = c(z) + wind_component(z)
    c_eff = c_sound + wind_component;

    % Analyze duct structure within the specified altitude band
    duct_mask = (alt_grid >= duct_band(1)) & (alt_grid <= duct_band(2));
    duct_alts = alt_grid(duct_mask);
    duct_c_eff = c_eff(duct_mask);

    % Identify duct: check if c_eff has a local maximum within the band
    % A duct exists when c_eff at some altitude in the band exceeds the
    % values at both the lower and upper boundaries of the band
    [c_eff_max, max_idx] = max(duct_c_eff);
    c_eff_lower = duct_c_eff(1);
    c_eff_upper = duct_c_eff(end);

    % Duct condition: local maximum exceeds boundary values
    duct_exists = (c_eff_max > c_eff_lower) && (c_eff_max > c_eff_upper) && ...
                  (max_idx > 1) && (max_idx < length(duct_c_eff));

    % Also check if source and receiver are within the duct altitude band
    source_in_band = (source_alt >= duct_band(1)) && (source_alt <= duct_band(2));
    receiver_in_band = (receiver_alt >= duct_band(1)) && (receiver_alt <= duct_band(2));

    % Determine duct trapping
    % A ray is duct-captured if:
    % 1) A duct exists (c_eff local maximum in band)
    % 2) Source is within the duct altitude band
    % 3) Receiver is within the duct altitude band
    % 4) The effective sound speed at source/receiver altitude is less than
    %    the duct maximum (ensures turning points exist)
    if duct_exists && source_in_band && receiver_in_band
        c_eff_source = interp1(alt_grid, c_eff, source_alt, 'linear');
        c_eff_receiver = interp1(alt_grid, c_eff, receiver_alt, 'linear');

        % Check turning point condition
        is_ducted = (c_eff_source < c_eff_max) && (c_eff_receiver < c_eff_max);
    else
        is_ducted = false;
    end

    % Identify actual duct boundaries (turning heights)
    if is_ducted
        % Find lower turning height: where c_eff = c_eff_source below the maximum
        alt_of_max = duct_alts(max_idx);
        lower_alts = duct_alts(duct_alts < alt_of_max);
        lower_c_eff = duct_c_eff(1:max_idx-1);

        if ~isempty(lower_alts)
            % Lower boundary: minimum c_eff below maximum (defines lower turning point)
            [~, lower_min_idx] = min(lower_c_eff);
            duct_lower = lower_alts(lower_min_idx);
        else
            duct_lower = duct_band(1);
        end

        upper_alts = duct_alts(duct_alts > alt_of_max);
        upper_c_eff = duct_c_eff(max_idx+1:end);

        if ~isempty(upper_alts)
            % Upper boundary: minimum c_eff above maximum
            [~, upper_min_idx] = min(upper_c_eff);
            duct_upper = upper_alts(upper_min_idx);
        else
            duct_upper = duct_band(2);
        end

        identified_duct_range = [duct_lower, duct_upper];
    else
        identified_duct_range = duct_band;
    end

    % Compute transmission losses
    % Ensure range is at least the reference range to avoid log of values < 1
    effective_range = max(horizontal_range, ref_range);

    % Free-field: spherical geometric spreading
    % TL_free = 20 * log10(r / r_ref)
    free_field_TL = 20 * log10(effective_range / ref_range);

    % Ducted: cylindrical spreading (energy confined to duct layer)
    % TL_duct = 10 * log10(r / r_ref)
    if is_ducted
        ducted_TL = 10 * log10(effective_range / ref_range);
    else
        % Not ducted — use free-field as fallback
        ducted_TL = free_field_TL;
    end

    % Compute duct advantage
    duct_advantage = free_field_TL - ducted_TL;

    % Build output struct
    duct_result.is_ducted = is_ducted;
    duct_result.ducted_TL_dB = ducted_TL;
    duct_result.free_field_TL_dB = free_field_TL;
    duct_result.duct_advantage_dB = duct_advantage;
    duct_result.duct_altitude_range_km = identified_duct_range;
    duct_result.method = 'stratospheric_duct';

end
