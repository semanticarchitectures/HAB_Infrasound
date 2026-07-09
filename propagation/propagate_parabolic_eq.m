function result = propagate_parabolic_eq(source_pos, receiver_pos, atm_profile, config)
% PROPAGATE_PARABOLIC_EQ Computes propagation using Parabolic Equation method
% for low-frequency (<0.5 Hz) infrasound.
%
% Physics Model: Standard Parabolic Equation (SPE) with narrow-angle
%   approximation for forward-propagating waves. Uses Crank-Nicolson
%   finite-difference marching in range with absorbing boundary conditions
%   at the domain ceiling.
%
% Key Physics:
%   - Diffraction effects (important at wavelengths > atmospheric structure sizes)
%   - Waveguide leakage from stratospheric duct
%   - Effective sound speed: c_eff(z) = c(z) + wind_component_along_propagation
%   - Transmission loss = 20*log10(|p(r)|/|p(r_ref)|)
%
% Input:
%   source_pos    - [x, y, alt] in km
%   receiver_pos  - [x, y, alt] in km
%   atm_profile   - struct (Atmospheric_Profile):
%     .altitude_km   - [1 x A] double
%     .temperature_K - [1 x A] double
%     .wind_speed_ms - [1 x A] double
%     .wind_dir_deg  - [1 x A] double
%     .density_kgm3  - [1 x A] double
%     .pressure_Pa   - [1 x A] double
%   config (optional) - struct:
%     .frequency_Hz      - reference frequency for PE computation (default 0.2 Hz)
%     .reference_range_km - default 1
%     .max_altitude_km    - computational domain ceiling (default 80)
%     .range_step_km      - PE marching step (default 0.1)
%
% Output:
%   result (struct):
%     .transmission_loss_dB - scalar (total loss relative to reference range)
%     .arrival_azimuth_deg  - scalar (0-360)
%     .arrival_elevation_deg - scalar
%     .slant_range_km       - scalar
%     .method               - 'parabolic_equation'
%
% References:
%   - Tappert, "The Parabolic Approximation Method" (1977)
%   - Collins, "A split-step Padé solution for the parabolic equation method" (1993)
%   - Jensen et al., "Computational Ocean Acoustics" (2011)
%
% See also: propagate_ray_trace, propagate_signal

    %% Input validation
    if ~isnumeric(source_pos) || numel(source_pos) ~= 3
        error('propagate_parabolic_eq:invalidInput', ...
            'source_pos must be a 3-element numeric vector [x, y, alt] in km.');
    end

    if ~isnumeric(receiver_pos) || numel(receiver_pos) ~= 3
        error('propagate_parabolic_eq:invalidInput', ...
            'receiver_pos must be a 3-element numeric vector [x, y, alt] in km.');
    end

    if ~isstruct(atm_profile)
        error('propagate_parabolic_eq:invalidInput', ...
            'atm_profile must be a struct.');
    end

    required_fields = {'altitude_km', 'temperature_K', 'wind_speed_ms', ...
                       'wind_dir_deg', 'density_kgm3', 'pressure_Pa'};
    for i = 1:length(required_fields)
        if ~isfield(atm_profile, required_fields{i})
            error('propagate_parabolic_eq:missingField', ...
                'atm_profile is missing required field: %s', required_fields{i});
        end
    end

    %% Configuration defaults
    if nargin < 4 || isempty(config)
        config = struct();
    end

    if ~isfield(config, 'frequency_Hz')
        config.frequency_Hz = 0.2;  % Typical low-frequency infrasound
    end

    if ~isfield(config, 'reference_range_km')
        config.reference_range_km = 1.0;
    end

    if ~isfield(config, 'max_altitude_km')
        config.max_altitude_km = 80.0;
    end

    if ~isfield(config, 'range_step_km')
        config.range_step_km = 0.1;
    end

    %% Validate frequency is appropriate for PE method
    if config.frequency_Hz > 0.5
        warning('propagate_parabolic_eq:frequencyHigh', ...
            'PE method is designed for frequencies < 0.5 Hz. Got %.3f Hz.', ...
            config.frequency_Hz);
    end

    %% Compute geometry
    dx = receiver_pos(1) - source_pos(1);
    dy = receiver_pos(2) - source_pos(2);
    dz = receiver_pos(3) - source_pos(3);

    horizontal_range_km = sqrt(dx^2 + dy^2);
    slant_range_km = sqrt(dx^2 + dy^2 + dz^2);

    % Arrival azimuth: angle from source to receiver (degrees from North)
    arrival_azimuth_deg = mod(atan2d(dx, dy), 360);

    % Arrival elevation angle
    if horizontal_range_km > 0
        arrival_elevation_deg = atand(dz / horizontal_range_km);
    else
        arrival_elevation_deg = sign(dz) * 90;
    end

    %% Handle degenerate case: source and receiver at same location
    if slant_range_km < 1e-6
        result.transmission_loss_dB = 0;
        result.arrival_azimuth_deg = 0;
        result.arrival_elevation_deg = 0;
        result.slant_range_km = 0;
        result.method = 'parabolic_equation';
        return;
    end

    %% Compute propagation direction for wind projection
    % Azimuth from source to receiver in radians (from North clockwise)
    prop_azimuth_rad = atan2(dx, dy);

    %% Set up PE computational domain
    freq = config.frequency_Hz;
    c0 = 340.0;  % Reference sound speed (m/s) - refined from profile below
    lambda = c0 / freq;  % Wavelength in meters (approximate for grid sizing)

    % Domain parameters
    z_max = config.max_altitude_km;  % km
    dr = config.range_step_km;       % km range step
    r_ref = config.reference_range_km;  % km reference range

    % Vertical grid spacing: ~lambda/10 for adequate sampling
    % At 0.2 Hz, lambda ~ 1700 m = 1.7 km, so dz ~ 0.17 km
    % Use a balance between resolution and computational cost
    dz_km = min(0.2, lambda / 1000 / 10);  % km
    dz_km = max(dz_km, 0.05);  % minimum 50m for numerical stability

    z_grid = 0:dz_km:z_max;  % altitude grid in km
    Nz = length(z_grid);

    % Range grid from reference range to horizontal range
    total_range_km = max(horizontal_range_km, r_ref + dr);

    % Clamp range to supported 1-4000 km
    if total_range_km > 4000
        warning('propagate_parabolic_eq:rangeExceeded', ...
            'Range %.1f km exceeds 4000 km maximum. Clamping to 4000 km.', total_range_km);
        total_range_km = 4000;
    end

    r_grid = r_ref:dr:total_range_km;
    Nr = length(r_grid);

    if Nr < 2
        % Range too short for PE marching; use simple geometric spreading
        TL = 20 * log10(slant_range_km / r_ref);
        result.transmission_loss_dB = TL;
        result.arrival_azimuth_deg = arrival_azimuth_deg;
        result.arrival_elevation_deg = arrival_elevation_deg;
        result.slant_range_km = slant_range_km;
        result.method = 'parabolic_equation';
        return;
    end

    %% Compute effective sound speed profile: c_eff(z) = c(z) + wind_along_path
    % Interpolate atmospheric profile to computational grid
    alt_data = atm_profile.altitude_km(:)';
    temp_data = atm_profile.temperature_K(:)';
    wind_spd_data = atm_profile.wind_speed_ms(:)';
    wind_dir_data = atm_profile.wind_dir_deg(:)';

    % Interpolate to z_grid
    temp_interp = interp1(alt_data, temp_data, z_grid, 'linear', 'extrap');
    wind_spd_interp = interp1(alt_data, wind_spd_data, z_grid, 'linear', 'extrap');
    wind_dir_interp = interp1(alt_data, wind_dir_data, z_grid, 'linear', 'extrap');

    % Adiabatic sound speed: c = sqrt(gamma * R_specific * T)
    gamma = 1.4;
    R_specific = 287.05;  % J/(kg*K) specific gas constant for dry air
    c_adiabatic = sqrt(gamma * R_specific * temp_interp);  % m/s

    % Wind component along propagation direction
    % Wind direction is "from" direction; project onto propagation azimuth
    wind_dir_rad = deg2rad(wind_dir_interp);
    wind_along = wind_spd_interp .* cos(wind_dir_rad - prop_azimuth_rad);

    % Effective sound speed profile
    c_eff = c_adiabatic + wind_along;  % m/s

    % Update reference sound speed to profile mean in propagation region
    c0 = mean(c_eff);
    k0 = 2 * pi * freq / c0;

    %% Compute refraction index squared: n^2(z) = (c0 / c_eff(z))^2
    n_squared = (c0 ./ c_eff).^2;

    %% Initialize PE field with Gaussian starter
    % Standard PE starter: Gaussian beam centered at source altitude
    source_alt_km = source_pos(3);
    receiver_alt_km = receiver_pos(3);

    % Gaussian starter half-width (related to wavelength)
    % For narrow-angle PE, use a beam width ~ a few wavelengths
    beam_width_km = 3.0 * lambda / 1000;  % km
    beam_width_km = max(beam_width_km, 1.0);  % minimum 1 km width

    % Initialize pressure field as complex envelope
    psi = exp(-((z_grid - source_alt_km).^2) / (2 * beam_width_km^2));
    psi = psi / max(abs(psi));  % Normalize
    psi = complex(psi);

    %% Absorbing layer at domain ceiling
    % Sponge layer in top 20% of domain to prevent reflections
    absorb_start = 0.8 * z_max;
    absorb_layer = zeros(1, Nz);
    above_sponge = z_grid > absorb_start;
    if any(above_sponge)
        % Quadratic ramp absorption coefficient
        absorb_dist = (z_grid(above_sponge) - absorb_start) / (z_max - absorb_start);
        absorb_layer(above_sponge) = 5.0 * absorb_dist.^2;  % absorption strength
    end

    %% Ground boundary: pressure-release (p = 0 at z = 0)
    % Enforce Dirichlet BC at ground for atmospheric PE

    %% Crank-Nicolson PE marching
    % Standard PE: (d/dr + ik0/2 * (n^2 - 1)) * psi = (i/(2*k0)) * d^2psi/dz^2
    %
    % Crank-Nicolson discretization:
    %   (I - alpha*T) * psi^(n+1) = (I + alpha*T) * psi^n + phase_shift
    %   where T is the tridiagonal second-derivative operator
    %   alpha = i * dr_m / (4 * k0 * dz_m^2)
    %   phase shift from refraction: exp(i * k0 * dr_m * (n^2 - 1) / 2)

    dr_m = dr * 1000;    % Convert km to meters for wavenumber calculations
    dz_m = dz_km * 1000; % Convert km to meters

    alpha = 1i * dr_m / (4 * k0 * dz_m^2);

    % Build tridiagonal matrix coefficients for the second derivative operator
    % T * psi: [psi(j-1) - 2*psi(j) + psi(j+1)] / dz^2 (but dz^2 absorbed in alpha)
    lower_diag = alpha * ones(1, Nz - 1);
    main_diag = -2 * alpha * ones(1, Nz);
    upper_diag = alpha * ones(1, Nz - 1);

    % Phase screen for refraction: applied at each range step
    phase_screen = exp(1i * k0 * dr_m * (n_squared - 1) / 2);

    % Apply absorbing layer as imaginary part of phase screen
    absorption_factor = exp(-absorb_layer * dr);

    % Store field amplitude at reference range for TL computation
    p_ref = NaN;

    % March in range using Crank-Nicolson scheme
    for ir = 1:Nr
        % Apply phase screen (refraction + absorption)
        psi = psi .* phase_screen .* absorption_factor;

        % Crank-Nicolson step for diffraction term:
        % Solve (I - alpha*T) * psi_new = (I + alpha*T) * psi_old
        % Using Thomas algorithm (tridiagonal solver)

        % Right-hand side: (I + alpha*T) * psi
        rhs = zeros(1, Nz);
        rhs(1) = (1 + main_diag(1)) * psi(1) + upper_diag(1) * psi(2);
        for j = 2:(Nz - 1)
            rhs(j) = lower_diag(j-1) * psi(j-1) + (1 + main_diag(j)) * psi(j) + ...
                     upper_diag(j) * psi(j+1);
        end
        rhs(Nz) = lower_diag(Nz-1) * psi(Nz-1) + (1 + main_diag(Nz)) * psi(Nz);

        % Left-hand side coefficients: (I - alpha*T)
        a_coeff = -lower_diag;  % sub-diagonal
        b_coeff = 1 - main_diag;  % main diagonal
        c_coeff = -upper_diag;  % super-diagonal

        % Ground boundary condition: pressure-release (psi = 0 at z = 0)
        rhs(1) = 0;
        b_coeff(1) = 1;
        c_coeff(1) = 0;

        % Top boundary: absorbing (psi = 0 at z_max)
        rhs(Nz) = 0;
        b_coeff(Nz) = 1;
        a_coeff(Nz-1) = 0;

        % Thomas algorithm (tridiagonal solve)
        psi = thomas_solve(a_coeff, b_coeff, c_coeff, rhs);

        % Cylindrical spreading correction: divide by sqrt(range)
        % (PE solves for sqrt(r) * p, so no additional correction needed
        %  in the field itself, but we track it for TL computation)

        % Record reference field amplitude
        if ir == 1
            % At first range step (closest to reference range)
            idx_src = find_nearest_index(z_grid, source_alt_km);
            p_ref = abs(psi(idx_src));
        end
    end

    %% Extract field at receiver altitude
    idx_recv = find_nearest_index(z_grid, receiver_alt_km);
    p_recv = abs(psi(idx_recv));

    %% Compute transmission loss
    % TL = 20*log10(|p(r)| / |p(r_ref)|)
    % Include cylindrical spreading correction: sqrt(r_ref / r)
    if p_ref > 0 && p_recv > 0
        % Cylindrical spreading is inherent in PE; correct for reference
        spreading_correction = sqrt(r_ref / total_range_km);
        TL = -20 * log10(p_recv / p_ref * spreading_correction);
    else
        % Fallback: geometric spreading + additional waveguide leakage
        TL = 20 * log10(total_range_km / r_ref) + compute_leakage_loss(total_range_km, c_eff, z_grid, source_alt_km);
    end

    % Ensure TL is non-negative (loss is positive)
    TL = max(TL, 0);

    %% Build output struct
    result.transmission_loss_dB = TL;
    result.arrival_azimuth_deg = arrival_azimuth_deg;
    result.arrival_elevation_deg = arrival_elevation_deg;
    result.slant_range_km = slant_range_km;
    result.method = 'parabolic_equation';

end

%% ====================== Local Functions ======================

function x = thomas_solve(a, b, c, d)
% THOMAS_SOLVE Solves a tridiagonal system using the Thomas algorithm.
%
% Solves: a(i)*x(i-1) + b(i)*x(i) + c(i)*x(i+1) = d(i)
%
% Input:
%   a - [1 x N-1] sub-diagonal coefficients
%   b - [1 x N]   main diagonal coefficients
%   c - [1 x N-1] super-diagonal coefficients
%   d - [1 x N]   right-hand side
%
% Output:
%   x - [1 x N] solution vector

    N = length(b);
    x = zeros(1, N);

    % Forward sweep
    c_prime = zeros(1, N - 1);
    d_prime = zeros(1, N);

    c_prime(1) = c(1) / b(1);
    d_prime(1) = d(1) / b(1);

    for i = 2:N-1
        denom = b(i) - a(i-1) * c_prime(i-1);
        c_prime(i) = c(i) / denom;
        d_prime(i) = (d(i) - a(i-1) * d_prime(i-1)) / denom;
    end
    d_prime(N) = (d(N) - a(N-1) * d_prime(N-1)) / (b(N) - a(N-1) * c_prime(N-1));

    % Back substitution
    x(N) = d_prime(N);
    for i = (N-1):-1:1
        x(i) = d_prime(i) - c_prime(i) * x(i+1);
    end
end

function idx = find_nearest_index(grid, value)
% FIND_NEAREST_INDEX Returns index of nearest grid point to value.
    [~, idx] = min(abs(grid - value));
end

function leakage_dB = compute_leakage_loss(range_km, c_eff, z_grid, source_alt_km)
% COMPUTE_LEAKAGE_LOSS Estimates additional loss from waveguide leakage
% when the PE field drops to zero (e.g., deep shadow zone).
%
% Uses a simplified model: waveguide leakage increases with range
% at a rate dependent on how well the duct traps energy.

    % Estimate duct quality: ratio of c_eff at source altitude to maximum
    idx_src = find_nearest_index(z_grid, source_alt_km);
    c_src = c_eff(idx_src);
    c_max = max(c_eff);

    % Duct strength parameter: stronger duct = less leakage
    duct_factor = c_src / c_max;  % ~0.85-1.0 typically

    % Leakage rate: ~0.1-1.0 dB/100km depending on duct quality
    % Weaker ducts (duct_factor closer to 1) leak more
    leakage_rate = 0.5 * (2.0 - duct_factor);  % dB per 100 km

    % Additional loss from waveguide leakage
    leakage_dB = leakage_rate * range_km / 100;
end
