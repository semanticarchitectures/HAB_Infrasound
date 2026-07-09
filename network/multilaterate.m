function loc_result = multilaterate(tdoa_matrix, detections, atm_profile)
% MULTILATERATE Performs TDOA-based source localization
%
% Uses iterative least-squares (Gauss-Newton) to solve the hyperbolic
% TDOA equations for source position. Requires at least 3 platforms.
% Computes per-path effective sound speed from the atmospheric profile
% using compute_time_of_flight for each source-to-receiver path.
%
% Input:
%   tdoa_matrix   - [P x P] double, seconds (TDOA between platform pairs)
%   detections    - struct array with .position [x,y] km per platform
%   atm_profile   - struct (Atmospheric_Profile)
%
% Output:
%   loc_result (struct):
%     .source_position   - [x, y] km (estimated source location)
%     .success           - logical
%     .residual          - scalar seconds (RMS TDOA residual)
%     .effective_speeds  - [P x 1] per-path effective sound speeds (m/s)
%
% Algorithm:
%   - Linearized Gauss-Newton iterative solver for TDOA hyperbolic equations
%   - Initial guess: centroid of detecting platforms
%   - Convergence: position change < 0.1 km between iterations
%   - Maximum 50 iterations to prevent infinite loops
%   - Per-path effective sound speed from atmospheric profile
%
% Requirements: 5.1, 5.2, 5.6

    %% Input validation
    if nargin < 3
        error('multilaterate:invalidInput', ...
            'tdoa_matrix, detections, and atm_profile are required.');
    end

    P = length(detections);

    if P < 3
        loc_result.source_position = [NaN, NaN];
        loc_result.success = false;
        loc_result.residual = NaN;
        loc_result.effective_speeds = NaN(P, 1);
        return;
    end

    if size(tdoa_matrix, 1) ~= P || size(tdoa_matrix, 2) ~= P
        error('multilaterate:invalidInput', ...
            'tdoa_matrix dimensions must match number of detections.');
    end

    %% Extract platform positions
    positions = zeros(P, 2);  % [x, y] in km
    for i = 1:P
        positions(i, :) = detections(i).position(1:2);
    end

    %% Compute initial per-path effective sound speeds
    % Use a default stratospheric altitude for source estimate (20 km)
    % and compute effective sound speed along each path
    default_alt = 20;  % km (stratospheric altitude)

    % Initial guess: centroid of detecting platforms
    x_est = mean(positions(:, 1));
    y_est = mean(positions(:, 2));

    effective_speeds = compute_effective_speeds(x_est, y_est, default_alt, ...
        positions, atm_profile);

    %% Gauss-Newton iterative solver
    max_iterations = 50;
    convergence_threshold = 0.1;  % km - position change threshold
    converged = false;

    for iter = 1:max_iterations
        % Compute predicted ranges from current estimate to each platform
        ranges = zeros(P, 1);
        for i = 1:P
            dx = positions(i, 1) - x_est;
            dy = positions(i, 2) - y_est;
            ranges(i) = sqrt(dx^2 + dy^2);
        end

        % Prevent division by zero for coincident points
        ranges = max(ranges, 1e-6);

        % Compute predicted TDOA values using per-path effective speeds
        % TDOA(i,j) = (range_j / c_j) - (range_i / c_i)
        % Use platform 1 as reference for the linearized system
        ref = 1;

        % Build linearized system: A * delta_pos = b
        % Using TDOA relative to reference platform
        num_eq = P - 1;
        A = zeros(num_eq, 2);
        b = zeros(num_eq, 1);

        range_ref = ranges(ref);
        speed_ref = effective_speeds(ref);

        for k = 1:num_eq
            j = k + 1;  % Platform index (skip reference)

            range_j = ranges(j);
            speed_j = effective_speeds(j);

            % Observed TDOA (j relative to reference)
            tdoa_observed = tdoa_matrix(ref, j);  % arrival_time(j) - arrival_time(ref)

            % Predicted TDOA from current position estimate
            % time_j - time_ref = range_j/speed_j - range_ref/speed_ref
            tdoa_predicted = (range_j * 1000 / speed_j) - (range_ref * 1000 / speed_ref);

            % Residual
            b(k) = tdoa_observed - tdoa_predicted;

            % Jacobian: partial derivatives of TDOA with respect to [x, y]
            % d(tdoa)/dx = d(range_j/c_j)/dx - d(range_ref/c_ref)/dx
            % d(range_i)/dx = (x_est - x_i) / range_i  (in km)
            % Convert to seconds: multiply by 1000/c_i (km -> m -> seconds)

            dx_j = x_est - positions(j, 1);
            dy_j = y_est - positions(j, 2);
            dx_ref = x_est - positions(ref, 1);
            dy_ref = y_est - positions(ref, 2);

            % Jacobian entries (derivative of predicted TDOA w.r.t. source position)
            A(k, 1) = (dx_j / range_j) * (1000 / speed_j) - ...
                      (dx_ref / range_ref) * (1000 / speed_ref);
            A(k, 2) = (dy_j / range_j) * (1000 / speed_j) - ...
                      (dy_ref / range_ref) * (1000 / speed_ref);
        end

        % Solve linearized system using least-squares (normal equations)
        % delta_pos = (A'*A) \ (A'*b)
        ATA = A' * A;

        % Check for singular matrix (degenerate geometry)
        if abs(det(ATA)) < 1e-20
            loc_result.source_position = [x_est, y_est];
            loc_result.success = false;
            loc_result.residual = NaN;
            loc_result.effective_speeds = effective_speeds;
            return;
        end

        delta_pos = ATA \ (A' * b);

        % Update position estimate (delta_pos is in km)
        x_est = x_est + delta_pos(1);
        y_est = y_est + delta_pos(2);

        % Update effective speeds for new position estimate
        effective_speeds = compute_effective_speeds(x_est, y_est, default_alt, ...
            positions, atm_profile);

        % Check convergence
        pos_change = sqrt(delta_pos(1)^2 + delta_pos(2)^2);
        if pos_change < convergence_threshold
            converged = true;
            break;
        end
    end

    %% Compute final RMS TDOA residual
    ranges_final = zeros(P, 1);
    for i = 1:P
        dx = positions(i, 1) - x_est;
        dy = positions(i, 2) - y_est;
        ranges_final(i) = sqrt(dx^2 + dy^2);
    end
    ranges_final = max(ranges_final, 1e-6);

    % Compute residuals for all unique pairs
    residuals = [];
    for i = 1:P
        for j = (i+1):P
            tdoa_obs = tdoa_matrix(i, j);
            tdoa_pred = (ranges_final(j) * 1000 / effective_speeds(j)) - ...
                        (ranges_final(i) * 1000 / effective_speeds(i));
            residuals = [residuals; tdoa_obs - tdoa_pred]; %#ok<AGROW>
        end
    end
    rms_residual = sqrt(mean(residuals.^2));

    %% Assemble output
    loc_result.source_position = [x_est, y_est];
    loc_result.success = converged;
    loc_result.residual = rms_residual;
    loc_result.effective_speeds = effective_speeds;

end


function eff_speeds = compute_effective_speeds(src_x, src_y, src_alt, positions, atm_profile)
% COMPUTE_EFFECTIVE_SPEEDS Computes per-path effective sound speed for each platform
%
% Uses compute_time_of_flight to get the effective sound speed along each
% source-to-receiver path through the atmospheric profile.
%
% Input:
%   src_x, src_y  - source position estimate (km)
%   src_alt       - source altitude (km)
%   positions     - [P x 2] platform positions (km)
%   atm_profile   - atmospheric profile struct
%
% Output:
%   eff_speeds    - [P x 1] effective sound speeds (m/s)

    P = size(positions, 1);
    eff_speeds = zeros(P, 1);

    % Default receiver altitude (stratospheric balloon altitude)
    receiver_alt = 20;  % km

    source_pos_3d = [src_x, src_y, src_alt];

    for i = 1:P
        receiver_pos_3d = [positions(i, 1), positions(i, 2), receiver_alt];

        % Use compute_time_of_flight to get path-specific effective speed
        tof = compute_time_of_flight(source_pos_3d, receiver_pos_3d, atm_profile);

        if tof.effective_speed_ms > 0
            eff_speeds(i) = tof.effective_speed_ms;
        else
            % Fallback to standard stratospheric sound speed
            eff_speeds(i) = 300;  % m/s approximate stratospheric sound speed
        end
    end

end
