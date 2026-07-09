function waveform = generate_source(source_config)
% GENERATE_SOURCE Top-level dispatcher that produces a pressure-time waveform
% for a configured infrasound source type.
%
% Validates all input parameters, selects the appropriate source sub-function
% based on the .type field, and ensures the output waveform struct contains
% explicit sample rate metadata and SI units.
%
% Input:
%   source_config (struct):
%     .type         - string: 'explosion'|'supersonic'|'rocket'|'microbarom'|'volcano'|'earthquake'
%     .params       - struct with type-specific physical parameters
%     .sample_rate  - (optional) scalar Hz (default 100, range 10-1000)
%     .duration     - scalar seconds (required for most types; explosion can auto-compute)
%
% Output:
%   waveform (struct):
%     .pressure     - [1 x N] double, Pascals
%     .time         - [1 x N] double, seconds
%     .sample_rate  - scalar Hz
%     .source_type  - string
%     .params       - struct (copy of input params for traceability)
%     .metadata     - struct with generation timestamp, model version
%
% Supported source types:
%   'explosion'   - Friedlander Equation with Kinney-Graham parameters (Sachs Scaling)
%   'supersonic'  - Whitham's F-Function (N-wave)
%   'rocket'      - Eldred's Distributed Source Model
%   'microbarom'  - Longuet-Higgins theory
%   'volcano'     - Helmholtz Resonator (tremor) / Acoustic Monopole-Dipole (explosive)
%   'earthquake'  - Rayleigh-Wave-to-Acoustic Coupling
%
% Error IDs:
%   'generate_source:invalidInput'    - source_config is not a struct
%   'generate_source:missingType'     - .type field is missing
%   'generate_source:invalidType'     - .type is not one of the 6 supported types
%   'generate_source:missingParams'   - .params field is missing or not a struct
%   'generate_source:invalidSampleRate' - .sample_rate is outside [10, 1000] Hz
%   'generate_source:invalidDuration' - .duration is not a positive scalar
%   'generate_source:invalidParams'   - type-specific parameter validation failed
%   'generate_source:invalidOutput'   - sub-function returned incomplete waveform struct
%
% All units SI: Pascals for pressure, seconds for time, Hz for sample rate.
%
% Requirements: 1.7, 1.8, 1.9
%
% See also: generate_explosion, generate_supersonic, generate_rocket,
%           generate_microbarom, generate_volcano, generate_earthquake,
%           validate_source_config

    %% 1. Validate source_config is a struct
    if ~isstruct(source_config)
        error('generate_source:invalidInput', ...
            'source_config must be a struct. Got: %s.', class(source_config));
    end

    %% 2. Validate .type field exists and is a valid string
    if ~isfield(source_config, 'type')
        error('generate_source:missingType', ...
            'source_config must contain a .type field.');
    end

    if ~ischar(source_config.type) && ~isstring(source_config.type)
        error('generate_source:invalidType', ...
            'source_config.type must be a string. Got: %s.', class(source_config.type));
    end

    valid_types = {'explosion', 'supersonic', 'rocket', 'microbarom', 'volcano', 'earthquake'};
    src_type = char(source_config.type);

    if ~ismember(src_type, valid_types)
        error('generate_source:invalidType', ...
            'source_config.type must be one of: %s. Got: ''%s''.', ...
            strjoin(valid_types, ', '), src_type);
    end

    %% 3. Validate .params field exists and is a struct
    if ~isfield(source_config, 'params')
        error('generate_source:missingParams', ...
            'source_config must contain a .params field.');
    end

    if ~isstruct(source_config.params)
        error('generate_source:missingParams', ...
            'source_config.params must be a struct. Got: %s.', class(source_config.params));
    end

    %% 4. Validate .sample_rate if provided (default 100, range 10-1000)
    if isfield(source_config, 'sample_rate') && ~isempty(source_config.sample_rate)
        if ~isnumeric(source_config.sample_rate) || ~isscalar(source_config.sample_rate)
            error('generate_source:invalidSampleRate', ...
                'source_config.sample_rate must be a numeric scalar.');
        end
        if source_config.sample_rate < 10 || source_config.sample_rate > 1000
            error('generate_source:invalidSampleRate', ...
                'source_config.sample_rate must be in [10, 1000] Hz. Got: %.2f.', ...
                source_config.sample_rate);
        end
    else
        % Apply default sample rate
        source_config.sample_rate = 100;
    end

    %% 5. Validate .duration if provided (must be positive scalar)
    % Duration is required for most types except explosion (which can auto-compute)
    if isfield(source_config, 'duration') && ~isempty(source_config.duration)
        if ~isnumeric(source_config.duration) || ~isscalar(source_config.duration)
            error('generate_source:invalidDuration', ...
                'source_config.duration must be a numeric scalar.');
        end
        if source_config.duration <= 0
            error('generate_source:invalidDuration', ...
                'source_config.duration must be > 0. Got: %.4f.', source_config.duration);
        end
    end

    %% 6. Validate type-specific parameters (fail-fast on invalid physics)
    params = source_config.params;
    validate_type_specific_params(src_type, params);

    %% 7. Dispatch to appropriate source sub-function
    switch src_type
        case 'explosion'
            waveform = generate_explosion(source_config);
        case 'supersonic'
            waveform = generate_supersonic(source_config);
        case 'rocket'
            waveform = generate_rocket(source_config);
        case 'microbarom'
            waveform = generate_microbarom(source_config);
        case 'volcano'
            waveform = generate_volcano(source_config);
        case 'earthquake'
            waveform = generate_earthquake(source_config);
    end

    %% 8. Verify output waveform struct completeness
    required_fields = {'pressure', 'time', 'sample_rate', 'source_type', 'params', 'metadata'};
    for i = 1:length(required_fields)
        if ~isfield(waveform, required_fields{i})
            error('generate_source:invalidOutput', ...
                'Source sub-function for ''%s'' did not produce required field: .%s.', ...
                src_type, required_fields{i});
        end
    end

    % Ensure sample_rate metadata is explicit in the output
    if ~isnumeric(waveform.sample_rate) || ~isscalar(waveform.sample_rate)
        error('generate_source:invalidOutput', ...
            'Output waveform.sample_rate must be a numeric scalar.');
    end

    % Ensure pressure and time are numeric arrays of the same length
    if ~isnumeric(waveform.pressure) || ~isnumeric(waveform.time)
        error('generate_source:invalidOutput', ...
            'Output waveform.pressure and .time must be numeric arrays.');
    end

    if length(waveform.pressure) ~= length(waveform.time)
        error('generate_source:invalidOutput', ...
            'Output waveform.pressure and .time must have the same length.');
    end

end

%% ========================================================================
%  TYPE-SPECIFIC PARAMETER VALIDATION
% =========================================================================
function validate_type_specific_params(src_type, params)
% Validates type-specific parameters before dispatch. Rejects invalid
% configurations with descriptive errors per Requirement 1.9.

    switch src_type
        case 'explosion'
            % Required: yield_kg > 0
            if ~isfield(params, 'yield_kg')
                error('generate_source:invalidParams', ...
                    'Explosion source requires params.yield_kg.');
            end
            if ~isnumeric(params.yield_kg) || ~isscalar(params.yield_kg)
                error('generate_source:invalidParams', ...
                    'params.yield_kg must be a numeric scalar.');
            end
            if params.yield_kg <= 0
                error('generate_source:invalidParams', ...
                    'params.yield_kg must be > 0 (TNT-equivalent yield in kg). Got: %g.', ...
                    params.yield_kg);
            end

        case 'supersonic'
            % Required: mach > 1.0, cross_section_area > 0
            if ~isfield(params, 'mach')
                error('generate_source:invalidParams', ...
                    'Supersonic source requires params.mach.');
            end
            if ~isnumeric(params.mach) || ~isscalar(params.mach)
                error('generate_source:invalidParams', ...
                    'params.mach must be a numeric scalar.');
            end
            if params.mach <= 1.0
                error('generate_source:invalidParams', ...
                    'params.mach must be > 1.0 for supersonic source. Got: %.4f.', ...
                    params.mach);
            end

            if ~isfield(params, 'cross_section_area')
                error('generate_source:invalidParams', ...
                    'Supersonic source requires params.cross_section_area.');
            end
            if ~isnumeric(params.cross_section_area) || ~isscalar(params.cross_section_area)
                error('generate_source:invalidParams', ...
                    'params.cross_section_area must be a numeric scalar.');
            end
            if params.cross_section_area <= 0
                error('generate_source:invalidParams', ...
                    'params.cross_section_area must be > 0 (m^2). Got: %g.', ...
                    params.cross_section_area);
            end

        case 'rocket'
            % Required: mass_flow_rate > 0, exit_velocity > 0, nozzle_diameter > 0
            if ~isfield(params, 'mass_flow_rate')
                error('generate_source:invalidParams', ...
                    'Rocket source requires params.mass_flow_rate.');
            end
            if ~isnumeric(params.mass_flow_rate) || ~isscalar(params.mass_flow_rate)
                error('generate_source:invalidParams', ...
                    'params.mass_flow_rate must be a numeric scalar.');
            end
            if params.mass_flow_rate <= 0
                error('generate_source:invalidParams', ...
                    'params.mass_flow_rate must be > 0 (kg/s). Got: %g.', ...
                    params.mass_flow_rate);
            end

            if ~isfield(params, 'exit_velocity')
                error('generate_source:invalidParams', ...
                    'Rocket source requires params.exit_velocity.');
            end
            if ~isnumeric(params.exit_velocity) || ~isscalar(params.exit_velocity)
                error('generate_source:invalidParams', ...
                    'params.exit_velocity must be a numeric scalar.');
            end
            if params.exit_velocity <= 0
                error('generate_source:invalidParams', ...
                    'params.exit_velocity must be > 0 (m/s). Got: %g.', ...
                    params.exit_velocity);
            end

            if ~isfield(params, 'nozzle_diameter')
                error('generate_source:invalidParams', ...
                    'Rocket source requires params.nozzle_diameter.');
            end
            if ~isnumeric(params.nozzle_diameter) || ~isscalar(params.nozzle_diameter)
                error('generate_source:invalidParams', ...
                    'params.nozzle_diameter must be a numeric scalar.');
            end
            if params.nozzle_diameter <= 0
                error('generate_source:invalidParams', ...
                    'params.nozzle_diameter must be > 0 (m). Got: %g.', ...
                    params.nozzle_diameter);
            end

        case 'microbarom'
            % Required: wave_height > 0, wave_period > 0
            if ~isfield(params, 'wave_height')
                error('generate_source:invalidParams', ...
                    'Microbarom source requires params.wave_height.');
            end
            if ~isnumeric(params.wave_height) || ~isscalar(params.wave_height)
                error('generate_source:invalidParams', ...
                    'params.wave_height must be a numeric scalar.');
            end
            if params.wave_height <= 0
                error('generate_source:invalidParams', ...
                    'params.wave_height must be > 0 (meters). Got: %g.', ...
                    params.wave_height);
            end

            if ~isfield(params, 'wave_period')
                error('generate_source:invalidParams', ...
                    'Microbarom source requires params.wave_period.');
            end
            if ~isnumeric(params.wave_period) || ~isscalar(params.wave_period)
                error('generate_source:invalidParams', ...
                    'params.wave_period must be a numeric scalar.');
            end
            if params.wave_period <= 0
                error('generate_source:invalidParams', ...
                    'params.wave_period must be > 0 (seconds). Got: %g.', ...
                    params.wave_period);
            end

        case 'volcano'
            % Required: vent_diameter > 0, eruption_rate > 0, eruption_type in {'tremor','explosive'}
            if ~isfield(params, 'vent_diameter')
                error('generate_source:invalidParams', ...
                    'Volcano source requires params.vent_diameter.');
            end
            if ~isnumeric(params.vent_diameter) || ~isscalar(params.vent_diameter)
                error('generate_source:invalidParams', ...
                    'params.vent_diameter must be a numeric scalar.');
            end
            if params.vent_diameter <= 0
                error('generate_source:invalidParams', ...
                    'params.vent_diameter must be > 0 (meters). Got: %g.', ...
                    params.vent_diameter);
            end

            if ~isfield(params, 'eruption_rate')
                error('generate_source:invalidParams', ...
                    'Volcano source requires params.eruption_rate.');
            end
            if ~isnumeric(params.eruption_rate) || ~isscalar(params.eruption_rate)
                error('generate_source:invalidParams', ...
                    'params.eruption_rate must be a numeric scalar.');
            end
            if params.eruption_rate <= 0
                error('generate_source:invalidParams', ...
                    'params.eruption_rate must be > 0 (m^3/s). Got: %g.', ...
                    params.eruption_rate);
            end

            if ~isfield(params, 'eruption_type')
                error('generate_source:invalidParams', ...
                    'Volcano source requires params.eruption_type.');
            end
            if ~ischar(params.eruption_type) && ~isstring(params.eruption_type)
                error('generate_source:invalidParams', ...
                    'params.eruption_type must be a string (''tremor'' or ''explosive'').');
            end
            if ~ismember(char(params.eruption_type), {'tremor', 'explosive'})
                error('generate_source:invalidParams', ...
                    'params.eruption_type must be ''tremor'' or ''explosive''. Got: ''%s''.', ...
                    char(params.eruption_type));
            end

        case 'earthquake'
            % Required: vertical_ground_velocity > 0
            if ~isfield(params, 'vertical_ground_velocity')
                error('generate_source:invalidParams', ...
                    'Earthquake source requires params.vertical_ground_velocity.');
            end
            if ~isnumeric(params.vertical_ground_velocity) || ~isscalar(params.vertical_ground_velocity)
                error('generate_source:invalidParams', ...
                    'params.vertical_ground_velocity must be a numeric scalar.');
            end
            if params.vertical_ground_velocity <= 0
                error('generate_source:invalidParams', ...
                    'params.vertical_ground_velocity must be > 0 (m/s). Got: %g.', ...
                    params.vertical_ground_velocity);
            end
    end

end
