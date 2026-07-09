function intersection = bearing_intersection(platform1_pos, bearing1, platform2_pos, bearing2)
% BEARING_INTERSECTION Estimates source location from 2-platform bearing intersection
%
% Finds the intersection point of two bearing lines, each defined by a platform
% position and a compass bearing (degrees from true north, clockwise). Uses
% parametric line equations to compute the intersection.
%
% The crossing angle between the two bearing lines must be >= 15 degrees for
% the geometry to be considered reliable. If the crossing angle is too shallow,
% the intersection is rejected (success = false).
%
% Input:
%   platform1_pos - [x, y] km
%   bearing1      - scalar degrees (0-360, from true north clockwise)
%   platform2_pos - [x, y] km
%   bearing2      - scalar degrees (0-360, from true north clockwise)
%
% Output:
%   intersection (struct):
%     .source_position  - [x, y] km (estimated source location)
%     .crossing_angle   - scalar degrees (angle between bearing lines, 0-180)
%     .success          - logical (false if crossing_angle < 15 degrees)
%     .method           - 'bearing_intersection'
%
% Physics:
%   Bearing lines are defined as:
%     P1 + t1 * dir1 = intersection point
%     P2 + t2 * dir2 = intersection point
%   where dir_i = [sind(bearing_i), cosd(bearing_i)] converts compass bearing
%   to a unit direction vector (sind for x/east, cosd for y/north).
%
%   Crossing angle = abs(bearing1 - bearing2), wrapped to [0, 180].
%   Intersection is rejected if crossing angle < 15 degrees.
%
% Requirements: 5.3, 5.5, 5.9

    % Validate inputs
    if ~isnumeric(platform1_pos) || numel(platform1_pos) ~= 2
        error('bearing_intersection:invalidInput', ...
            'platform1_pos must be a 2-element numeric vector [x, y] in km.');
    end
    if ~isnumeric(platform2_pos) || numel(platform2_pos) ~= 2
        error('bearing_intersection:invalidInput', ...
            'platform2_pos must be a 2-element numeric vector [x, y] in km.');
    end
    if ~isnumeric(bearing1) || ~isscalar(bearing1)
        error('bearing_intersection:invalidInput', ...
            'bearing1 must be a scalar degrees (0-360).');
    end
    if ~isnumeric(bearing2) || ~isscalar(bearing2)
        error('bearing_intersection:invalidInput', ...
            'bearing2 must be a scalar degrees (0-360).');
    end

    % Initialize output struct
    intersection.source_position = [NaN, NaN];
    intersection.crossing_angle = NaN;
    intersection.success = false;
    intersection.method = 'bearing_intersection';

    % Compute crossing angle: absolute difference wrapped to [0, 180]
    angle_diff = abs(bearing1 - bearing2);
    crossing_angle = min(angle_diff, 360 - angle_diff);
    intersection.crossing_angle = crossing_angle;

    % Reject if crossing angle < 15 degrees (geometry too shallow)
    if crossing_angle < 15
        return;
    end

    % Convert bearings to direction vectors in [x, y] (east, north) coordinates
    % Compass bearing: 0 = north, 90 = east, measured clockwise
    % dir_x = sind(bearing), dir_y = cosd(bearing)
    dir1 = [sind(bearing1), cosd(bearing1)];
    dir2 = [sind(bearing2), cosd(bearing2)];

    % Parametric line intersection:
    %   P1 + t1 * dir1 = P2 + t2 * dir2
    %   Rearranging: t1 * dir1 - t2 * dir2 = P2 - P1
    %
    % In matrix form:
    %   [dir1_x, -dir2_x] [t1]   [P2_x - P1_x]
    %   [dir1_y, -dir2_y] [t2] = [P2_y - P1_y]

    % Build the 2x2 system
    A = [dir1(1), -dir2(1); ...
         dir1(2), -dir2(2)];

    b = [platform2_pos(1) - platform1_pos(1); ...
         platform2_pos(2) - platform1_pos(2)];

    % Check determinant (should be non-zero since crossing_angle >= 15 deg)
    det_A = A(1,1) * A(2,2) - A(1,2) * A(2,1);

    if abs(det_A) < 1e-12
        % Lines are essentially parallel (should not happen if crossing_angle >= 15)
        return;
    end

    % Solve for t1 and t2
    t = A \ b;
    t1 = t(1);

    % Compute intersection point using platform 1's line
    source_x = platform1_pos(1) + t1 * dir1(1);
    source_y = platform1_pos(2) + t1 * dir1(2);

    intersection.source_position = [source_x, source_y];
    intersection.success = true;

end
