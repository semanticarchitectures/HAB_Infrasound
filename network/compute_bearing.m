function bearing = compute_bearing(platform_pos, source_pos)
% COMPUTE_BEARING Computes direction-of-arrival (azimuth) from platform to source
%
% Computes the compass bearing from a platform position to a source position
% using the convention: 0 degrees = true north, increasing clockwise.
%
% The bearing is computed as:
%   bearing = atan2d(source_x - platform_x, source_y - platform_y)
% where x is the east axis and y is the north axis, giving a compass bearing
% measured clockwise from true north.
%
% Input:
%   platform_pos  - [x, y] km (platform position)
%   source_pos    - [x, y] km (source position)
%
% Output:
%   bearing       - scalar degrees (0-360, measured from true north clockwise)
%
% Physics:
%   In a local tangent plane coordinate system where x points east and y points
%   north, the compass bearing from platform to source is:
%     theta = atan2d(dx, dy)
%   where dx = source_x - platform_x, dy = source_y - platform_y.
%   The result is wrapped to [0, 360) degrees.
%
% Requirements: 5.3, 5.5, 5.9

    % Validate inputs
    if ~isnumeric(platform_pos) || numel(platform_pos) ~= 2
        error('compute_bearing:invalidInput', ...
            'platform_pos must be a 2-element numeric vector [x, y] in km.');
    end
    if ~isnumeric(source_pos) || numel(source_pos) ~= 2
        error('compute_bearing:invalidInput', ...
            'source_pos must be a 2-element numeric vector [x, y] in km.');
    end

    % Compute displacement from platform to source
    dx = source_pos(1) - platform_pos(1);  % East component (km)
    dy = source_pos(2) - platform_pos(2);  % North component (km)

    % Compute bearing using atan2d(east, north) for compass convention
    % atan2d(dx, dy) gives angle from north (y-axis) measured clockwise
    bearing = atan2d(dx, dy);

    % Wrap to [0, 360) range
    bearing = mod(bearing, 360);

end
