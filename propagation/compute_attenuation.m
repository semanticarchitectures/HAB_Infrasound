function attenuation = compute_attenuation(range_km, frequency_Hz, atm_profile, config)
% COMPUTE_ATTENUATION Computes total attenuation (geometric + atmospheric absorption)
%
% Combines inverse-distance spherical spreading loss with frequency-dependent
% classical and rotational absorption coefficients computed from atmospheric
% conditions along the propagation path.
%
% Input:
%   range_km      - scalar or vector, propagation range in km
%   frequency_Hz  - scalar or vector, signal frequency in Hz
%   atm_profile   - struct (Atmospheric_Profile) with:
%     .altitude_km    - [1 x A] altitude grid (km)
%     .temperature_K  - [1 x A] temperature (K) at each altitude
%     .pressure_Pa    - [1 x A] atmospheric pressure (Pa) at each altitude
%     .humidity_pct   - [1 x A] relative humidity (%) at each altitude
%   config (optional) - struct:
%     .reference_range_km - scalar (default 1.0)
%     .path_altitude_km   - mean altitude for absorption calculation (default 20)
%
% Output:
%   attenuation (struct):
%     .geometric_loss_dB    - scalar/vector, geometric spreading loss (dB)
%     .absorption_loss_dB   - scalar/vector, atmospheric absorption loss (dB)
%     .total_loss_dB        - scalar/vector, sum of geometric + absorption
%     .reference_range_km   - scalar, reference range used
%
% Physics:
%   Geometric: TL_geo = 20*log10(r / r_ref) for spherical spreading
%   Classical absorption: alpha_class = (freq^2 / P_ref) * f(T, P)
%   Rotational absorption: alpha_rot = f(freq, T)
%   Total absorption integrated over path distance
%
% Requirements: 2.4, 2.5

    %% Input validation
    if nargin < 3
        error('compute_attenuation:invalidInput', ...
            'At least range_km, frequency_Hz, and atm_profile are required.');
    end

    % Set default config
    if nargin < 4 || isempty(config)
        config = struct();
    end
    if ~isfield(config, 'reference_range_km')
        config.reference_range_km = 1.0;  % Default 1 km reference range
    end
    if ~isfield(config, 'path_altitude_km')
        config.path_altitude_km = 20.0;  % Default mean path altitude (stratospheric)
    end

    % Validate inputs
    if any(range_km <= 0)
        error('compute_attenuation:invalidRange', ...
            'Range must be positive (km).');
    end
    if any(frequency_Hz <= 0)
        error('compute_attenuation:invalidFrequency', ...
            'Frequency must be positive (Hz).');
    end
    if config.reference_range_km <= 0
        error('compute_attenuation:invalidRefRange', ...
            'Reference range must be positive (km).');
    end

    %% Geometric spreading loss (spherical)
    % TL_geo = 20*log10(r / r_ref) in dB
    r_ref = config.reference_range_km;
    geometric_loss_dB = 20 * log10(range_km / r_ref);

    %% Atmospheric absorption
    % Interpolate atmospheric conditions at the mean path altitude
    path_alt = config.path_altitude_km;
    T_path = interp1(atm_profile.altitude_km, atm_profile.temperature_K, path_alt, 'linear', 'extrap');
    P_path = interp1(atm_profile.altitude_km, atm_profile.pressure_Pa, path_alt, 'linear', 'extrap');
    H_path = interp1(atm_profile.altitude_km, atm_profile.humidity_pct, path_alt, 'linear', 'extrap');

    % Reference conditions (sea level standard atmosphere)
    T_ref = 293.15;   % Reference temperature (K) - 20 deg C
    P_ref = 101325.0; % Reference pressure (Pa) - sea level

    % Normalized temperature and pressure
    T_ratio = T_path / T_ref;
    P_ratio = P_path / P_ref;

    % Compute humidity contribution to molecular relaxation
    % Molar concentration of water vapor (from relative humidity and temperature)
    % Saturation vapor pressure (simplified formula based on temperature ratio)
    psat = 101325 * 10^(-6.8346 * (273.16 / T_path)^1.261 + 4.6151);
    h = H_path * psat / P_path;  % Molar concentration of water vapor (%)

    % Oxygen relaxation frequency (Hz)
    fr_O = P_ratio * (24 + 4.04e4 * h * (0.02 + h) / (0.391 + h));

    % Nitrogen relaxation frequency (Hz)
    fr_N = P_ratio * T_ratio^(-0.5) * (9 + 280 * h * exp(-4.170 * (T_ratio^(-1/3) - 1)));

    %% Classical and rotational absorption coefficient (dB/km)
    % Based on ISO 9613-1 / Bass et al. atmospheric absorption model
    % Adapted for infrasound frequency range

    % Frequency in Hz (ensure column operation for broadcasting)
    f = frequency_Hz(:)';  % Row vector

    % Classical absorption (viscous + thermal conduction losses)
    % alpha_class ~ f^2 * T^(1/2) / P  (simplified form)
    % Using Sutherland & Bass (2004) formulation for infrasound
    alpha_classical = 1.84e-11 * (1 / P_ratio) * T_ratio^(0.5) * f.^2;

    % Rotational absorption (molecular relaxation - O2 and N2)
    % Oxygen relaxation contribution
    alpha_O2 = 0.01275 * exp(-2239.1 / T_path) * P_ratio * ...
        (fr_O ./ (fr_O^2 + f.^2)) .* f.^2;

    % Nitrogen relaxation contribution
    alpha_N2 = 0.1068 * exp(-3352.0 / T_path) * P_ratio * ...
        (fr_N ./ (fr_N^2 + f.^2)) .* f.^2;

    % Total absorption coefficient in Nepers/m, convert to dB/km
    % Factor: 1 Np/m = 8685.89 dB/km (since 20*log10(e) = 8.6859 dB/Np, * 1000 m/km)
    alpha_total_dB_per_km = 8.6859 * (alpha_classical + alpha_O2 + alpha_N2) * 1000;

    %% Total absorption loss over propagation distance
    % absorption_loss_dB = alpha_total_dB_per_km * range_km
    % Handle vector broadcasting: range_km may be a vector, frequency_Hz may be a vector
    % If both are vectors of same size, element-wise multiply
    % If one is scalar, MATLAB broadcasts automatically
    if isscalar(range_km) || isscalar(alpha_total_dB_per_km)
        absorption_loss_dB = alpha_total_dB_per_km .* range_km;
    elseif length(range_km) == length(alpha_total_dB_per_km)
        absorption_loss_dB = alpha_total_dB_per_km .* range_km;
    else
        % Create a matrix: [num_ranges x num_frequencies]
        absorption_loss_dB = range_km(:) * alpha_total_dB_per_km;
    end

    %% Total loss
    total_loss_dB = geometric_loss_dB + absorption_loss_dB;

    %% Assemble output struct
    attenuation.geometric_loss_dB = geometric_loss_dB;
    attenuation.absorption_loss_dB = absorption_loss_dB;
    attenuation.total_loss_dB = total_loss_dB;
    attenuation.reference_range_km = r_ref;

end
