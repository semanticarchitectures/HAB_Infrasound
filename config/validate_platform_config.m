function result = validate_platform_config(platform_config)
% VALIDATE_PLATFORM_CONFIG Validates platform configuration and enforces
% SWaP-C constraints for high-altitude balloon platforms.
%
% Input:
%   platform_config (struct): A platform configuration struct with fields:
%     .type              - string: 'zero_pressure' or 'super_pressure'
%     .altitude_km       - scalar (15-30 km)
%     .payload_mass_kg   - scalar (max 2.4 kg)
%     .power_nominal_W   - scalar (max 4.5 W)
%     .power_peak_W      - scalar (max 18 W)
%     .pendulum_freq     - scalar Hz (0.20-0.25)
%     .spin_freq         - scalar Hz (0.01-0.1)
%     .spin_amp          - scalar Pa (max 0.002)
%
% Output:
%   result (struct):
%     .valid  - logical, true if configuration passes all checks
%     .errors - cell array of error message strings (empty if valid)

    result.valid = true;
    result.errors = {};

    % Helper: append error and mark invalid
    function add_error(msg)
        result.valid = false;
        result.errors{end + 1} = msg;
    end

    %% Check input is a struct
    if ~isstruct(platform_config)
        add_error('platform_config must be a struct.');
        return;
    end

    %% Validate .type field
    if ~isfield(platform_config, 'type')
        add_error('platform_config missing required field: type');
    elseif ~ischar(platform_config.type) && ~isstring(platform_config.type)
        add_error('platform_config.type must be a string.');
    elseif ~ismember(char(platform_config.type), {'zero_pressure', 'super_pressure'})
        add_error(sprintf('platform_config.type must be "zero_pressure" or "super_pressure". Got "%s".', ...
            char(platform_config.type)));
    end

    %% Validate altitude_km (15-30 km)
    if ~isfield(platform_config, 'altitude_km')
        add_error('platform_config missing required field: altitude_km');
    elseif ~isnumeric(platform_config.altitude_km) || ~isscalar(platform_config.altitude_km)
        add_error('platform_config.altitude_km must be a numeric scalar.');
    elseif platform_config.altitude_km < 15 || platform_config.altitude_km > 30
        add_error(sprintf('platform_config.altitude_km must be in [15, 30] km. Got %.2f.', ...
            platform_config.altitude_km));
    end

    %% Validate payload_mass_kg (max 2.4 kg)
    if ~isfield(platform_config, 'payload_mass_kg')
        add_error('platform_config missing required field: payload_mass_kg');
    elseif ~isnumeric(platform_config.payload_mass_kg) || ~isscalar(platform_config.payload_mass_kg)
        add_error('platform_config.payload_mass_kg must be a numeric scalar.');
    elseif platform_config.payload_mass_kg > 2.4
        add_error(sprintf('SWaP-C violation: payload_mass_kg must be <= 2.4 kg. Got %.4f.', ...
            platform_config.payload_mass_kg));
    end

    %% Validate power_nominal_W (max 4.5 W)
    if ~isfield(platform_config, 'power_nominal_W')
        add_error('platform_config missing required field: power_nominal_W');
    elseif ~isnumeric(platform_config.power_nominal_W) || ~isscalar(platform_config.power_nominal_W)
        add_error('platform_config.power_nominal_W must be a numeric scalar.');
    elseif platform_config.power_nominal_W > 4.5
        add_error(sprintf('SWaP-C violation: power_nominal_W must be <= 4.5 W. Got %.4f.', ...
            platform_config.power_nominal_W));
    end

    %% Validate power_peak_W (max 18 W)
    if ~isfield(platform_config, 'power_peak_W')
        add_error('platform_config missing required field: power_peak_W');
    elseif ~isnumeric(platform_config.power_peak_W) || ~isscalar(platform_config.power_peak_W)
        add_error('platform_config.power_peak_W must be a numeric scalar.');
    elseif platform_config.power_peak_W > 18
        add_error(sprintf('SWaP-C violation: power_peak_W must be <= 18 W. Got %.4f.', ...
            platform_config.power_peak_W));
    end

    %% Validate pendulum_freq (0.20-0.25 Hz)
    if ~isfield(platform_config, 'pendulum_freq')
        add_error('platform_config missing required field: pendulum_freq');
    elseif ~isnumeric(platform_config.pendulum_freq) || ~isscalar(platform_config.pendulum_freq)
        add_error('platform_config.pendulum_freq must be a numeric scalar.');
    elseif platform_config.pendulum_freq < 0.20 || platform_config.pendulum_freq > 0.25
        add_error(sprintf('platform_config.pendulum_freq must be in [0.20, 0.25] Hz. Got %.4f.', ...
            platform_config.pendulum_freq));
    end

    %% Validate spin_freq (0.01-0.1 Hz)
    if ~isfield(platform_config, 'spin_freq')
        add_error('platform_config missing required field: spin_freq');
    elseif ~isnumeric(platform_config.spin_freq) || ~isscalar(platform_config.spin_freq)
        add_error('platform_config.spin_freq must be a numeric scalar.');
    elseif platform_config.spin_freq < 0.01 || platform_config.spin_freq > 0.1
        add_error(sprintf('platform_config.spin_freq must be in [0.01, 0.1] Hz. Got %.4f.', ...
            platform_config.spin_freq));
    end

    %% Validate spin_amp (max 0.002 Pa)
    if ~isfield(platform_config, 'spin_amp')
        add_error('platform_config missing required field: spin_amp');
    elseif ~isnumeric(platform_config.spin_amp) || ~isscalar(platform_config.spin_amp)
        add_error('platform_config.spin_amp must be a numeric scalar.');
    elseif platform_config.spin_amp > 0.002
        add_error(sprintf('platform_config.spin_amp must be <= 0.002 Pa. Got %.6f.', ...
            platform_config.spin_amp));
    end

end
