function tdoa_matrix = compute_tdoa(detections, atm_profile) %#ok<INUSD>
% COMPUTE_TDOA Computes TDOA values between all platform pairs
%
% Computes the Time-Difference-of-Arrival matrix for all platform pairs
% based on their recorded arrival times. The timing resolution is 10 ms
% (1/fs at 100 Hz sampling rate).
%
% Input:
%   detections    - struct array with fields per platform:
%     .time_of_arrival - scalar seconds (absolute detection time)
%     .position        - [x, y] km
%     .platform_id     - string
%   atm_profile   - struct (Atmospheric_Profile)
%
% Output:
%   tdoa_matrix   - [P x P] double, seconds (TDOA between platform pairs)
%                   tdoa_matrix(i,j) = arrival_time(j) - arrival_time(i)
%
% Physics:
%   TDOA is computed as simple subtraction of arrival times.
%   Resolution = 1/fs = 10 ms at 100 Hz sampling rate.
%   The matrix is antisymmetric: tdoa_matrix(i,j) = -tdoa_matrix(j,i)
%   Diagonal elements are zero.
%
% Requirements: 5.1, 5.6

    %% Input validation
    if nargin < 2
        error('compute_tdoa:invalidInput', ...
            'detections and atm_profile are required.');
    end

    % atm_profile is accepted for interface consistency with the network model
    % and for future use in path-dependent TDOA refinement.

    if isempty(detections)
        error('compute_tdoa:invalidInput', ...
            'detections array must be non-empty.');
    end

    % Validate required fields in detections
    required_fields = {'time_of_arrival', 'position', 'platform_id'};
    for f = 1:length(required_fields)
        if ~isfield(detections, required_fields{f})
            error('compute_tdoa:invalidInput', ...
                'detections must have field: %s', required_fields{f});
        end
    end

    %% Timing resolution
    % At 100 Hz sampling, the timing resolution is 1/100 = 0.01 seconds (10 ms)
    fs = 100;  % Hz
    timing_resolution = 1 / fs;  % 0.01 seconds = 10 ms

    %% Compute TDOA matrix
    P = length(detections);  % Number of platforms

    % Extract arrival times
    arrival_times = zeros(1, P);
    for i = 1:P
        arrival_times(i) = detections(i).time_of_arrival;
    end

    % Quantize arrival times to timing resolution (10 ms)
    arrival_times_quantized = round(arrival_times / timing_resolution) * timing_resolution;

    % Compute TDOA matrix: tdoa_matrix(i,j) = arrival_time(j) - arrival_time(i)
    % This produces an antisymmetric matrix with zeros on the diagonal
    tdoa_matrix = zeros(P, P);
    for i = 1:P
        for j = 1:P
            tdoa_matrix(i, j) = arrival_times_quantized(j) - arrival_times_quantized(i);
        end
    end

end
