function result = validate_config(config)
% VALIDATE_CONFIG Validates all required fields and types in a scenario
% configuration struct. Checks that all top-level fields exist and are the
% correct types (struct arrays, scalars, strings as appropriate).
%
% Input:
%   config (struct): A scenario configuration struct to validate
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

    %% Check top-level struct
    if ~isstruct(config)
        add_error('Configuration must be a struct.');
        return;
    end

    %% Required top-level fields and expected types
    % Field name, expected type check description
    required_fields = {
        'sources',        'struct';
        'platforms',      'struct';
        'atmosphere',     'struct';
        'detection',      'struct';
        'network',        'struct';
        'evaluation',     'struct';
        'output_dir',     'string';
        'batch_id',       'string';
        'random_seed',    'uint32';
        'format_version', 'string';
    };

    for i = 1:size(required_fields, 1)
        fname = required_fields{i, 1};
        ftype = required_fields{i, 2};

        if ~isfield(config, fname)
            add_error(sprintf('Missing required field: %s', fname));
            continue;
        end

        val = config.(fname);

        switch ftype
            case 'struct'
                if ~isstruct(val)
                    add_error(sprintf('Field "%s" must be a struct, got %s.', fname, class(val)));
                end
            case 'string'
                if ~ischar(val) && ~isstring(val)
                    add_error(sprintf('Field "%s" must be a string or char array, got %s.', fname, class(val)));
                end
            case 'uint32'
                if ~isa(val, 'uint32')
                    % Allow numeric scalars that can be interpreted as uint32
                    if isnumeric(val) && isscalar(val) && val >= 0 && val == floor(val)
                        % Acceptable: numeric integer value
                    else
                        add_error(sprintf('Field "%s" must be a uint32 scalar, got %s.', fname, class(val)));
                    end
                end
        end
    end

    %% Validate sources struct array fields
    if isfield(config, 'sources') && isstruct(config.sources)
        source_required = {'type', 'params', 'sample_rate', 'duration', 'position', 'onset_time'};
        for s = 1:numel(config.sources)
            for j = 1:length(source_required)
                if ~isfield(config.sources(s), source_required{j})
                    add_error(sprintf('sources(%d) missing required field: %s', s, source_required{j}));
                end
            end
            % Type checks for source fields
            if isfield(config.sources(s), 'type') && ~ischar(config.sources(s).type) && ~isstring(config.sources(s).type)
                add_error(sprintf('sources(%d).type must be a string.', s));
            end
            if isfield(config.sources(s), 'params') && ~isstruct(config.sources(s).params)
                add_error(sprintf('sources(%d).params must be a struct.', s));
            end
            if isfield(config.sources(s), 'sample_rate') && (~isnumeric(config.sources(s).sample_rate) || ~isscalar(config.sources(s).sample_rate))
                add_error(sprintf('sources(%d).sample_rate must be a numeric scalar.', s));
            end
            if isfield(config.sources(s), 'duration') && (~isnumeric(config.sources(s).duration) || ~isscalar(config.sources(s).duration))
                add_error(sprintf('sources(%d).duration must be a numeric scalar.', s));
            end
            if isfield(config.sources(s), 'position') && (~isnumeric(config.sources(s).position) || length(config.sources(s).position) ~= 3)
                add_error(sprintf('sources(%d).position must be a numeric [1x3] vector [lat, lon, alt].', s));
            end
            if isfield(config.sources(s), 'onset_time') && (~isnumeric(config.sources(s).onset_time) || ~isscalar(config.sources(s).onset_time))
                add_error(sprintf('sources(%d).onset_time must be a numeric scalar.', s));
            end
        end
    end

    %% Validate platforms struct array fields
    if isfield(config, 'platforms') && isstruct(config.platforms)
        platform_required = {'type', 'altitude_km', 'position', 'pendulum_freq', ...
            'pendulum_amp', 'wind_noise_rms', 'spin_freq', 'spin_amp', ...
            'payload_mass_kg', 'power_nominal_W', 'power_peak_W', 'sensor'};
        for p = 1:numel(config.platforms)
            for j = 1:length(platform_required)
                if ~isfield(config.platforms(p), platform_required{j})
                    add_error(sprintf('platforms(%d) missing required field: %s', p, platform_required{j}));
                end
            end
            % Type checks
            if isfield(config.platforms(p), 'type')
                ptype = config.platforms(p).type;
                if ~ischar(ptype) && ~isstring(ptype)
                    add_error(sprintf('platforms(%d).type must be a string.', p));
                elseif ~ismember(char(ptype), {'zero_pressure', 'super_pressure'})
                    add_error(sprintf('platforms(%d).type must be "zero_pressure" or "super_pressure", got "%s".', p, char(ptype)));
                end
            end
            if isfield(config.platforms(p), 'altitude_km') && (~isnumeric(config.platforms(p).altitude_km) || ~isscalar(config.platforms(p).altitude_km))
                add_error(sprintf('platforms(%d).altitude_km must be a numeric scalar.', p));
            end
            if isfield(config.platforms(p), 'sensor') && ~isstruct(config.platforms(p).sensor)
                add_error(sprintf('platforms(%d).sensor must be a struct.', p));
            end
        end
    end

    %% Validate atmosphere struct fields
    if isfield(config, 'atmosphere') && isstruct(config.atmosphere)
        atm_required = {'source', 'altitude_km', 'temperature_K', 'wind_speed_ms', ...
            'wind_dir_deg', 'density_kgm3', 'pressure_Pa', 'humidity_pct', ...
            'region', 'time_period', 'version'};
        for j = 1:length(atm_required)
            if ~isfield(config.atmosphere, atm_required{j})
                add_error(sprintf('atmosphere missing required field: %s', atm_required{j}));
            end
        end
        % Validate source field value
        if isfield(config.atmosphere, 'source')
            valid_sources = {'ECMWF', 'NCEP', 'HWM', 'NRLMSISE'};
            src_val = config.atmosphere.source;
            if (ischar(src_val) || isstring(src_val)) && ~ismember(char(src_val), valid_sources)
                add_error(sprintf('atmosphere.source must be one of: ECMWF, NCEP, HWM, NRLMSISE. Got "%s".', char(src_val)));
            end
        end
        % Validate altitude range
        if isfield(config.atmosphere, 'altitude_km') && isnumeric(config.atmosphere.altitude_km)
            if max(config.atmosphere.altitude_km) < 80
                add_error('atmosphere.altitude_km must extend to at least 80 km.');
            end
        end
        % Validate region sub-struct
        if isfield(config.atmosphere, 'region') && isstruct(config.atmosphere.region)
            if ~isfield(config.atmosphere.region, 'lat_range')
                add_error('atmosphere.region missing required field: lat_range');
            end
            if ~isfield(config.atmosphere.region, 'lon_range')
                add_error('atmosphere.region missing required field: lon_range');
            end
        end
        % Validate time_period sub-struct
        if isfield(config.atmosphere, 'time_period') && isstruct(config.atmosphere.time_period)
            if ~isfield(config.atmosphere.time_period, 'start')
                add_error('atmosphere.time_period missing required field: start');
            end
            if ~isfield(config.atmosphere.time_period, 'end')
                add_error('atmosphere.time_period missing required field: end');
            end
        end
    end

    %% Validate detection config fields
    if isfield(config, 'detection') && isstruct(config.detection)
        det_required = {'threshold_dB', 'bands_of_interest', 'fft_window_length', 'fft_overlap_pct'};
        for j = 1:length(det_required)
            if ~isfield(config.detection, det_required{j})
                add_error(sprintf('detection missing required field: %s', det_required{j}));
            end
        end
        if isfield(config.detection, 'threshold_dB') && (~isnumeric(config.detection.threshold_dB) || ~isscalar(config.detection.threshold_dB))
            add_error('detection.threshold_dB must be a numeric scalar.');
        end
        if isfield(config.detection, 'bands_of_interest') && (~isnumeric(config.detection.bands_of_interest) || size(config.detection.bands_of_interest, 2) ~= 2)
            add_error('detection.bands_of_interest must be a numeric [B x 2] matrix.');
        end
        if isfield(config.detection, 'fft_window_length') && (~isnumeric(config.detection.fft_window_length) || ~isscalar(config.detection.fft_window_length))
            add_error('detection.fft_window_length must be a numeric scalar.');
        end
        if isfield(config.detection, 'fft_overlap_pct') && (~isnumeric(config.detection.fft_overlap_pct) || ~isscalar(config.detection.fft_overlap_pct))
            add_error('detection.fft_overlap_pct must be a numeric scalar.');
        end
    end

    %% Validate network config fields
    if isfield(config, 'network') && isstruct(config.network)
        net_required = {'topology', 'platforms', 'max_error_km', 'sound_speed_uncertainty_km_s'};
        for j = 1:length(net_required)
            if ~isfield(config.network, net_required{j})
                add_error(sprintf('network missing required field: %s', net_required{j}));
            end
        end
        if isfield(config.network, 'topology')
            topo = config.network.topology;
            if (ischar(topo) || isstring(topo)) && ~ismember(char(topo), {'hub_spoke', 'mesh', 'swarm'})
                add_error(sprintf('network.topology must be "hub_spoke", "mesh", or "swarm". Got "%s".', char(topo)));
            end
        end
        if isfield(config.network, 'max_error_km') && (~isnumeric(config.network.max_error_km) || ~isscalar(config.network.max_error_km))
            add_error('network.max_error_km must be a numeric scalar.');
        end
        if isfield(config.network, 'sound_speed_uncertainty_km_s') && (~isnumeric(config.network.sound_speed_uncertainty_km_s) || ~isscalar(config.network.sound_speed_uncertainty_km_s))
            add_error('network.sound_speed_uncertainty_km_s must be a numeric scalar.');
        end
    end

    %% Validate evaluation config fields
    if isfield(config, 'evaluation') && isstruct(config.evaluation)
        eval_required = {'num_trials', 'accuracy_threshold_km', 'min_platforms', ...
            'reference_spectra', 'cost_params'};
        for j = 1:length(eval_required)
            if ~isfield(config.evaluation, eval_required{j})
                add_error(sprintf('evaluation missing required field: %s', eval_required{j}));
            end
        end
        if isfield(config.evaluation, 'num_trials') && (~isnumeric(config.evaluation.num_trials) || ~isscalar(config.evaluation.num_trials))
            add_error('evaluation.num_trials must be a numeric scalar.');
        end
        if isfield(config.evaluation, 'accuracy_threshold_km') && (~isnumeric(config.evaluation.accuracy_threshold_km) || ~isscalar(config.evaluation.accuracy_threshold_km))
            add_error('evaluation.accuracy_threshold_km must be a numeric scalar.');
        end
        if isfield(config.evaluation, 'min_platforms') && (~isnumeric(config.evaluation.min_platforms) || ~isscalar(config.evaluation.min_platforms))
            add_error('evaluation.min_platforms must be a numeric scalar.');
        end
        if isfield(config.evaluation, 'cost_params') && ~isstruct(config.evaluation.cost_params)
            add_error('evaluation.cost_params must be a struct.');
        end
        % Validate cost_params sub-fields
        if isfield(config.evaluation, 'cost_params') && isstruct(config.evaluation.cost_params)
            cost_required = {'capital', 'sustainment_per_day', 'mtbf_days', 'service_life_days'};
            for j = 1:length(cost_required)
                if ~isfield(config.evaluation.cost_params, cost_required{j})
                    add_error(sprintf('evaluation.cost_params missing required field: %s', cost_required{j}));
                end
            end
        end
    end

end
