function ellipse = compute_error_ellipse(detections, loc_result, network_config)
% COMPUTE_ERROR_ELLIPSE Computes localization error ellipse from geometry and uncertainties
%
% Computes the localization error ellipse based on three uncertainty contributors:
%   1. Geometric Dilution of Precision (GDOP) from the Jacobian of the
%      multilateration problem (platform geometry relative to source)
%   2. Timing uncertainty derived from sensor sampling interval and SNR:
%      sigma_t = 1 / (fs * sqrt(2 * SNR_linear))  [Cramér-Rao bound]
%   3. Propagation model uncertainty from configurable sound speed uncertainty:
%      sigma_v * range / c^2
%
% The error ellipse is computed from the covariance matrix of the position estimate.
% Eigenvalues of the covariance matrix give the semi-axes squared, and eigenvectors
% give the orientation of the error ellipse.
%
% If the multilateration diverged (loc_result.success == false) or the computed
% semi-major axis exceeds the configurable threshold (max_error_km), the
% localization is reported as failed and the system falls back to bearing-only
% reporting.
%
% Input:
%   detections      - struct array with .position [x,y] km, .snr_dB scalar
%   loc_result      - struct from multilaterate with:
%                       .source_position [x,y] km
%                       .success logical
%                       .effective_speeds [Px1] m/s (optional)
%   network_config  - struct:
%     .max_error_km              - scalar (error threshold for failure)
%     .sound_speed_uncertainty_km_s - scalar (km/s, typically 0.005-0.02)
%     .timing_resolution_s       - scalar (default 0.01 s = 10 ms)
%
% Output:
%   ellipse (struct):
%     .semi_major_km    - scalar (semi-major axis of error ellipse in km)
%     .semi_minor_km    - scalar (semi-minor axis in km)
%     .orientation_deg  - scalar (orientation of semi-major axis, degrees from north)
%     .localization_failed - logical (true if semi_major > max_error_km or multilateration failed)
%     .failure_reason   - string (if failed, otherwise empty)
%
% Physics:
%   - GDOP is computed from the Jacobian matrix of the TDOA equations
%   - Timing uncertainty: sigma_t = 1 / (fs * sqrt(2 * SNR_linear))
%     Higher SNR → lower timing error (Cramér-Rao lower bound)
%   - Sound speed uncertainty contribution: sigma_v * range / c^2
%   - The position covariance matrix is: Cov = (J' * W * J)^-1
%     where W is the inverse of the measurement noise covariance
%   - Error ellipse from eigendecomposition of Cov: eigenvalues give semi-axes^2,
%     eigenvectors give orientation
%   - Failure condition: semi_major > max_error_km → fall back to bearing-only
%
% Requirements: 5.7, 5.8

    %% Input validation
    if nargin < 3
        error('compute_error_ellipse:invalidInput', ...
            'detections, loc_result, and network_config are required.');
    end

    P = length(detections);

    % Set defaults for network_config fields if not provided
    if ~isfield(network_config, 'timing_resolution_s')
        network_config.timing_resolution_s = 0.01;  % 10 ms default
    end
    if ~isfield(network_config, 'max_error_km')
        network_config.max_error_km = 50;  % 50 km default threshold
    end
    if ~isfield(network_config, 'sound_speed_uncertainty_km_s')
        network_config.sound_speed_uncertainty_km_s = 0.01;  % 10 m/s default
    end

    %% Handle multilateration failure case
    if ~loc_result.success
        ellipse.semi_major_km = Inf;
        ellipse.semi_minor_km = Inf;
        ellipse.orientation_deg = 0;
        ellipse.localization_failed = true;
        ellipse.failure_reason = 'Multilateration did not converge';
        return;
    end

    %% Handle degenerate cases (fewer than 3 platforms)
    if P < 3
        ellipse.semi_major_km = Inf;
        ellipse.semi_minor_km = Inf;
        ellipse.orientation_deg = 0;
        ellipse.localization_failed = true;
        ellipse.failure_reason = 'Insufficient platforms for error ellipse (need >= 3)';
        return;
    end

    %% Extract parameters
    source_pos = loc_result.source_position(1:2);  % [x, y] km
    fs = 1 / network_config.timing_resolution_s;   % Effective sampling rate (Hz)
    sigma_v = network_config.sound_speed_uncertainty_km_s;  % km/s

    % Get effective sound speeds (m/s) - use provided values or default
    if isfield(loc_result, 'effective_speeds') && ~isempty(loc_result.effective_speeds)
        eff_speeds = loc_result.effective_speeds;  % m/s
    else
        eff_speeds = 300 * ones(P, 1);  % Default stratospheric sound speed (m/s)
    end

    %% Extract platform positions and compute geometry
    positions = zeros(P, 2);
    snr_values = zeros(P, 1);
    for i = 1:P
        positions(i, :) = detections(i).position(1:2);
        if isfield(detections(i), 'snr_dB')
            snr_values(i) = detections(i).snr_dB;
        else
            snr_values(i) = 10;  % Default moderate SNR
        end
    end

    %% Compute ranges from source to each platform (km)
    ranges_km = zeros(P, 1);
    for i = 1:P
        dx = positions(i, 1) - source_pos(1);
        dy = positions(i, 2) - source_pos(2);
        ranges_km(i) = sqrt(dx^2 + dy^2);
    end
    ranges_km = max(ranges_km, 1e-6);  % Prevent division by zero

    %% Compute timing uncertainty for each platform (seconds)
    % Timing uncertainty derived from sensor sampling interval and SNR-based
    % arrival time estimation error (Req 5.7).
    % Uses Cramér-Rao lower bound: sigma_t = 1 / (fs * sqrt(2 * SNR_linear))
    % This ensures higher SNR produces lower timing uncertainty.
    % At very low SNR (< 0 dB), caps SNR_linear at 1 to prevent extreme values.
    % fs is derived from timing_resolution_s (the sensor sampling interval).
    sigma_t = zeros(P, 1);
    for i = 1:P
        snr_linear = 10^(snr_values(i) / 10);
        snr_linear = max(snr_linear, 1);  % Minimum effective SNR of 0 dB
        sigma_t(i) = 1 / (fs * sqrt(2 * snr_linear));
    end

    %% Compute sound speed uncertainty contribution (seconds)
    % The uncertainty in arrival time due to sound speed uncertainty:
    % delta_t = sigma_v * range / c^2
    % sigma_v in km/s, range in km, c in km/s → result in seconds
    sigma_speed = zeros(P, 1);
    for i = 1:P
        c_km_s = eff_speeds(i) / 1000;  % Convert m/s to km/s
        sigma_speed(i) = sigma_v * ranges_km(i) / (c_km_s^2);
    end

    %% Compute total measurement uncertainty per TDOA pair (seconds)
    % Total timing variance for each platform measurement
    sigma_total = sqrt(sigma_t.^2 + sigma_speed.^2);

    %% Build Jacobian matrix for TDOA equations
    % Using platform 1 as reference, the TDOA equations are:
    % tdoa(1,j) = range_j/c_j - range_1/c_1
    % Jacobian: d(tdoa)/d(source_pos)
    ref = 1;
    num_eq = P - 1;
    J = zeros(num_eq, 2);

    for k = 1:num_eq
        j = k + 1;  % Platform index

        % Unit vectors from source to each platform (in km)
        dx_j = positions(j, 1) - source_pos(1);
        dy_j = positions(j, 2) - source_pos(2);
        dx_ref = positions(ref, 1) - source_pos(1);
        dy_ref = positions(ref, 2) - source_pos(2);

        % Derivative of range/c with respect to source position
        % d(range_j)/dx = -(x_j - x_src) / range_j  (source moves, range changes)
        % Convert to seconds: multiply by 1/(c_j in km/s) = 1000/c_j(m/s)
        c_j_km_s = eff_speeds(j) / 1000;
        c_ref_km_s = eff_speeds(ref) / 1000;

        % Jacobian: partial derivative of (range_j/c_j - range_ref/c_ref) w.r.t. source [x,y]
        % d(tdoa_{ref,j})/dx_src = -(dx_j/range_j)/c_j + (dx_ref/range_ref)/c_ref
        J(k, 1) = -(dx_j / ranges_km(j)) / c_j_km_s + (dx_ref / ranges_km(ref)) / c_ref_km_s;
        J(k, 2) = -(dy_j / ranges_km(j)) / c_j_km_s + (dy_ref / ranges_km(ref)) / c_ref_km_s;
    end

    %% Build measurement noise covariance matrix for TDOA pairs
    % TDOA(1,j) = t_j - t_1, so variance = sigma_j^2 + sigma_1^2
    % Covariance between TDOA(1,j) and TDOA(1,k): sigma_1^2 (shared reference)
    R = zeros(num_eq, num_eq);
    sigma_ref_sq = sigma_total(ref)^2;

    for i = 1:num_eq
        for j = 1:num_eq
            if i == j
                % Diagonal: var(t_{i+1} - t_1) = sigma_{i+1}^2 + sigma_1^2
                R(i, j) = sigma_total(i + 1)^2 + sigma_ref_sq;
            else
                % Off-diagonal: cov(t_{i+1}-t_1, t_{j+1}-t_1) = sigma_1^2
                R(i, j) = sigma_ref_sq;
            end
        end
    end

    %% Compute position covariance matrix
    % Cov_pos = (J' * R^-1 * J)^-1
    % This is the Cramér-Rao lower bound on position estimation error

    % Check if J has sufficient rank
    JTRinvJ = J' * (R \ J);

    if abs(det(JTRinvJ)) < 1e-30
        % Degenerate geometry - cannot compute meaningful error ellipse
        ellipse.semi_major_km = Inf;
        ellipse.semi_minor_km = Inf;
        ellipse.orientation_deg = 0;
        ellipse.localization_failed = true;
        ellipse.failure_reason = 'Degenerate platform geometry (singular covariance)';
        return;
    end

    Cov_pos = inv(JTRinvJ);

    % Ensure covariance matrix is symmetric (numerical stability)
    Cov_pos = (Cov_pos + Cov_pos') / 2;

    %% Extract error ellipse from covariance matrix eigendecomposition
    [V, D] = eig(Cov_pos);
    eigenvalues = diag(D);

    % Eigenvalues should be positive (covariance is positive definite)
    % Handle numerical issues
    eigenvalues = max(eigenvalues, 0);

    % Semi-axes are square roots of eigenvalues (1-sigma)
    % For a 95% confidence ellipse, multiply by sqrt(chi2inv(0.95, 2)) ≈ 2.448
    % Here we report 1-sigma error ellipse (consistent with standard GDOP reporting)
    semi_axes = sqrt(eigenvalues);

    % Identify semi-major and semi-minor
    [semi_major_km, idx_major] = max(semi_axes);
    semi_minor_km = min(semi_axes);

    % Compute orientation from eigenvector of largest eigenvalue
    % Angle from north (y-axis), measured clockwise (compass convention)
    major_eigvec = V(:, idx_major);
    % atan2d(east_component, north_component) gives compass bearing
    orientation_deg = atan2d(major_eigvec(1), major_eigvec(2));
    orientation_deg = mod(orientation_deg, 180);  % Ambiguity: ellipse symmetric about 180 deg

    %% Check failure condition
    max_error_km = network_config.max_error_km;

    if semi_major_km > max_error_km
        localization_failed = true;
        failure_reason = sprintf('Error ellipse semi-major (%.1f km) exceeds threshold (%.1f km)', ...
            semi_major_km, max_error_km);
    else
        localization_failed = false;
        failure_reason = '';
    end

    %% Assemble output
    ellipse.semi_major_km = semi_major_km;
    ellipse.semi_minor_km = semi_minor_km;
    ellipse.orientation_deg = orientation_deg;
    ellipse.localization_failed = localization_failed;
    ellipse.failure_reason = failure_reason;

end
