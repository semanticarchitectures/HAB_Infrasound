function result = validate_source_config(source_config)
% VALIDATE_SOURCE_CONFIG Validates source-type-specific parameter validity.
% Checks that the source type is recognized and that all required parameters
% for that source type are present and within physically valid ranges.
%
% Input:
%   source_config (struct): A source configuration struct with fields:
%     .type        - string: source type identifier
%     .params      - struct: type-specific parameters
%     .sample_rate - scalar Hz
%     .duration    - scalar seconds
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
    if ~isstruct(source_config)
        add_error('source_config must be a struct.');
        return;
    end

    %% Validate .type field
    valid_types = {'explosion', 'supersonic', 'rocket', 'microbarom', 'volcano', 'earthquake'};

    if ~isfield(source_config, 'type')
        add_error('source_config missing required field: type');
    elseif ~ischar(source_config.type) && ~isstring(source_config.type)
        add_error('source_config.type must be a string.');
    elseif ~ismember(char(source_config.type), valid_types)
        add_error(sprintf('source_config.type must be one of: %s. Got "%s".', ...
            strjoin(valid_types, ', '), char(source_config.type)));
    end

    %% Validate sample_rate
    if ~isfield(source_config, 'sample_rate')
        add_error('source_config missing required field: sample_rate');
    elseif ~isnumeric(source_config.sample_rate) || ~isscalar(source_config.sample_rate)
        add_error('source_config.sample_rate must be a numeric scalar.');
    elseif source_config.sample_rate < 10 || source_config.sample_rate > 1000
        add_error(sprintf('source_config.sample_rate must be in [10, 1000] Hz. Got %.2f.', ...
            source_config.sample_rate));
    end

    %% Validate duration
    if ~isfield(source_config, 'duration')
        add_error('source_config missing required field: duration');
    elseif ~isnumeric(source_config.duration) || ~isscalar(source_config.duration)
        add_error('source_config.duration must be a numeric scalar.');
    elseif source_config.duration <= 0
        add_error(sprintf('source_config.duration must be > 0. Got %.4f.', ...
            source_config.duration));
    end

    %% Validate .params field exists
    if ~isfield(source_config, 'params')
        add_error('source_config missing required field: params');
        return;
    elseif ~isstruct(source_config.params)
        add_error('source_config.params must be a struct.');
        return;
    end

    %% Validate type-specific parameters
    if ~isfield(source_config, 'type') || (~ischar(source_config.type) && ~isstring(source_config.type))
        return; % Cannot validate params without a valid type
    end

    src_type = char(source_config.type);
    params = source_config.params;

    switch src_type
        case 'explosion'
            % Required: .yield_kg > 0
            if ~isfield(params, 'yield_kg')
                add_error('explosion source missing required param: yield_kg');
            elseif ~isnumeric(params.yield_kg) || ~isscalar(params.yield_kg)
                add_error('params.yield_kg must be a numeric scalar.');
            elseif params.yield_kg <= 0
                add_error(sprintf('params.yield_kg must be > 0. Got %.4f.', params.yield_kg));
            end

        case 'supersonic'
            % Required: .mach > 1.0, .cross_section_area > 0
            if ~isfield(params, 'mach')
                add_error('supersonic source missing required param: mach');
            elseif ~isnumeric(params.mach) || ~isscalar(params.mach)
                add_error('params.mach must be a numeric scalar.');
            elseif params.mach <= 1.0
                add_error(sprintf('params.mach must be > 1.0 for supersonic source. Got %.4f.', params.mach));
            end

            if ~isfield(params, 'cross_section_area')
                add_error('supersonic source missing required param: cross_section_area');
            elseif ~isnumeric(params.cross_section_area) || ~isscalar(params.cross_section_area)
                add_error('params.cross_section_area must be a numeric scalar.');
            elseif params.cross_section_area <= 0
                add_error(sprintf('params.cross_section_area must be > 0. Got %.4f.', params.cross_section_area));
            end

        case 'rocket'
            % Required: .mass_flow_rate > 0, .exit_velocity > 0, .nozzle_diameter > 0
            if ~isfield(params, 'mass_flow_rate')
                add_error('rocket source missing required param: mass_flow_rate');
            elseif ~isnumeric(params.mass_flow_rate) || ~isscalar(params.mass_flow_rate)
                add_error('params.mass_flow_rate must be a numeric scalar.');
            elseif params.mass_flow_rate <= 0
                add_error(sprintf('params.mass_flow_rate must be > 0. Got %.4f.', params.mass_flow_rate));
            end

            if ~isfield(params, 'exit_velocity')
                add_error('rocket source missing required param: exit_velocity');
            elseif ~isnumeric(params.exit_velocity) || ~isscalar(params.exit_velocity)
                add_error('params.exit_velocity must be a numeric scalar.');
            elseif params.exit_velocity <= 0
                add_error(sprintf('params.exit_velocity must be > 0. Got %.4f.', params.exit_velocity));
            end

            if ~isfield(params, 'nozzle_diameter')
                add_error('rocket source missing required param: nozzle_diameter');
            elseif ~isnumeric(params.nozzle_diameter) || ~isscalar(params.nozzle_diameter)
                add_error('params.nozzle_diameter must be a numeric scalar.');
            elseif params.nozzle_diameter <= 0
                add_error(sprintf('params.nozzle_diameter must be > 0. Got %.4f.', params.nozzle_diameter));
            end

        case 'microbarom'
            % Required: .wave_height > 0, .wave_period > 0
            if ~isfield(params, 'wave_height')
                add_error('microbarom source missing required param: wave_height');
            elseif ~isnumeric(params.wave_height) || ~isscalar(params.wave_height)
                add_error('params.wave_height must be a numeric scalar.');
            elseif params.wave_height <= 0
                add_error(sprintf('params.wave_height must be > 0. Got %.4f.', params.wave_height));
            end

            if ~isfield(params, 'wave_period')
                add_error('microbarom source missing required param: wave_period');
            elseif ~isnumeric(params.wave_period) || ~isscalar(params.wave_period)
                add_error('params.wave_period must be a numeric scalar.');
            elseif params.wave_period <= 0
                add_error(sprintf('params.wave_period must be > 0. Got %.4f.', params.wave_period));
            end

        case 'volcano'
            % Required: .vent_diameter > 0, .eruption_rate > 0, .eruption_type in {'tremor','explosive'}
            if ~isfield(params, 'vent_diameter')
                add_error('volcano source missing required param: vent_diameter');
            elseif ~isnumeric(params.vent_diameter) || ~isscalar(params.vent_diameter)
                add_error('params.vent_diameter must be a numeric scalar.');
            elseif params.vent_diameter <= 0
                add_error(sprintf('params.vent_diameter must be > 0. Got %.4f.', params.vent_diameter));
            end

            if ~isfield(params, 'eruption_rate')
                add_error('volcano source missing required param: eruption_rate');
            elseif ~isnumeric(params.eruption_rate) || ~isscalar(params.eruption_rate)
                add_error('params.eruption_rate must be a numeric scalar.');
            elseif params.eruption_rate <= 0
                add_error(sprintf('params.eruption_rate must be > 0. Got %.4f.', params.eruption_rate));
            end

            if ~isfield(params, 'eruption_type')
                add_error('volcano source missing required param: eruption_type');
            elseif ~ischar(params.eruption_type) && ~isstring(params.eruption_type)
                add_error('params.eruption_type must be a string.');
            elseif ~ismember(char(params.eruption_type), {'tremor', 'explosive'})
                add_error(sprintf('params.eruption_type must be "tremor" or "explosive". Got "%s".', ...
                    char(params.eruption_type)));
            end

        case 'earthquake'
            % Required: .vertical_ground_velocity >= 0 (non-negative)
            if ~isfield(params, 'vertical_ground_velocity')
                add_error('earthquake source missing required param: vertical_ground_velocity');
            elseif ~isnumeric(params.vertical_ground_velocity) || ~isscalar(params.vertical_ground_velocity)
                add_error('params.vertical_ground_velocity must be a numeric scalar.');
            elseif params.vertical_ground_velocity < 0
                add_error(sprintf('params.vertical_ground_velocity must be non-negative. Got %.4f.', ...
                    params.vertical_ground_velocity));
            end

        otherwise
            % Type already validated above; this is a safety fallback
    end

end
