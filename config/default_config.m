function config = default_config()
% DEFAULT_CONFIG Returns a default Scenario_Configuration struct with all fields
% defined per the system design specification.
%
% Output:
%   config (struct): A complete scenario configuration with default values
%     .sources       - struct array with source_config + position + onset_time
%     .platforms     - struct array with platform_config + sensor_config
%     .atmosphere    - Atmospheric_Profile struct (from default_atmospheric_profile)
%     .detection     - detection_config struct
%     .network       - network_config struct
%     .evaluation    - eval_config struct
%     .output_dir    - string, path for output files
%     .batch_id      - string, unique batch identifier
%     .random_seed   - uint32, seed for reproducibility
%     .format_version - string, serialization format version

    %% Sources (struct array, one default explosion source)
    source_entry.type = 'explosion';
    source_entry.params.yield_kg = 1.0;
    source_entry.sample_rate = 100;       % Hz
    source_entry.duration = 60;           % seconds
    source_entry.position = [0, 0, 0];    % [lat, lon, alt] or [x, y, alt] in km
    source_entry.onset_time = 0;          % seconds from scenario start

    config.sources = source_entry;

    %% Platforms (struct array, one default super-pressure platform)
    platform_entry.type = 'super_pressure';
    platform_entry.altitude_km = 20;
    platform_entry.position = [100, 0];         % [lat, lon] or [x, y] in km
    platform_entry.pendulum_freq = 0.22;        % Hz (0.20-0.25)
    platform_entry.pendulum_amp = 0.003;        % Pa
    platform_entry.wind_noise_rms = 0.005;      % Pa
    platform_entry.spin_freq = 0.05;            % Hz (0.01-0.1)
    platform_entry.spin_amp = 0.002;            % Pa (max 0.002)
    platform_entry.payload_mass_kg = 2.4;       % max 2.4
    platform_entry.power_nominal_W = 4.5;       % max 4.5
    platform_entry.power_peak_W = 18;           % max 18
    platform_entry.station_keep_radius_km = 50; % km (super_pressure only)

    % Sensor config embedded in platform
    platform_entry.sensor.freq_low = 0.05;          % Hz
    platform_entry.sensor.freq_high = 20;           % Hz
    platform_entry.sensor.filter_order = 2;
    platform_entry.sensor.noise_floor_Pa = 0.002;
    platform_entry.sensor.dynamic_range_dB = 100;
    platform_entry.sensor.sample_rate = 100;        % Hz
    platform_entry.sensor.adc_bits = 24;
    platform_entry.sensor.num_channels = 3;
    platform_entry.sensor.triad_spacing = 1.0;      % meters

    config.platforms = platform_entry;

    %% Atmosphere
    config.atmosphere = default_atmospheric_profile();

    %% Detection config
    config.detection.threshold_dB = 6;                          % dB (0-40)
    config.detection.bands_of_interest = [0.1, 2.0; 2.0, 10.0]; % [B x 2] Hz
    config.detection.fft_window_length = 1024;                  % samples (>=1024)
    config.detection.fft_overlap_pct = 50;                      % percent (0-75)

    %% Network config
    config.network.topology = 'hub_spoke';
    config.network.platforms = config.platforms;
    config.network.max_error_km = 50;
    config.network.sound_speed_uncertainty_km_s = 0.005;

    %% Evaluation config
    config.evaluation.num_trials = 100;                 % (100-10000)
    config.evaluation.accuracy_threshold_km = 10;
    config.evaluation.min_platforms = 3;
    config.evaluation.reference_spectra = struct();     % empty library placeholder
    config.evaluation.cost_params.capital = 15000;
    config.evaluation.cost_params.sustainment_per_day = 50;
    config.evaluation.cost_params.mtbf_days = 60;
    config.evaluation.cost_params.service_life_days = 90;

    %% Output and metadata
    config.output_dir = './output';
    config.batch_id = 'default_batch';
    config.random_seed = uint32(42);
    config.format_version = '1.0';

end
