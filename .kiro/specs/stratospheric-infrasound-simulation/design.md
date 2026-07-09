# Design Document

## Overview

This design describes the architecture of a modular, end-to-end stratospheric infrasound simulation system implemented in MATLAB. The system models the complete signal chain from physics-based source waveform generation, through atmospheric propagation, platform noise injection, sensor response, detection processing, multi-platform network localization, and mission effectiveness evaluation. The design supports rapid trade studies comparing network architectures (hub-and-spoke, swarm, high-end) against diverse threat scenarios with full Monte Carlo analysis capability.

The simulation is structured as a sequential pipeline orchestrated by a top-level engine that composes independent modules. Each module operates on well-defined interfaces (structs with explicit field contracts), enabling independent development, testing, and replacement. The design prioritizes vectorized computation for performance, strict SI units throughout, and IEEE 754 double-precision fidelity for waveform serialization round-trips.

Key design decisions:
- **MATLAB as primary language** — leverages built-in DSP toolbox (`butter`, `filter`, `fft`), matrix operations, and plotting for rapid prototyping in an engineering environment.
- **Struct-based data passing** — lightweight, transparent, and compatible with MATLAB's workspace introspection. No OOP overhead for data containers.
- **Module-per-file architecture** — each physical domain (source, propagation, sensor, platform, network) is an isolated function or package, combined only at the orchestration layer.
- **Configuration-driven execution** — scenarios are defined as nested struct configurations (serializable to JSON) enabling batch execution and reproducibility.

## Architecture

The system follows a layered pipeline architecture with strict unidirectional data flow:

```mermaid
graph TD
    A[Scenario Configuration] --> B[Simulation Engine<br/>Orchestrator]
    B --> C[Source Model]
    B --> D[Propagation Model]
    B --> E[Platform Model]
    B --> F[Sensor Model]
    B --> G[Detection Pipeline]
    B --> H[Network Model]
    B --> I[Mission Evaluator]
    B --> J[Output & Visualization]
    
    C -->|pressure waveform| D
    D -->|attenuated + delayed signal| E
    E -->|signal + platform noise| F
    F -->|filtered sensor output| G
    G -->|detection events| H
    H -->|localization results| I
    I -->|MOE/MOP metrics| J
    
    K[Atmospheric Profile] --> D
    K --> E
    K --> H
    
    L[Cross-Cue Interface] --> G
    L --> H
```

### Pipeline Stages

1. **Source Generation** — produces pressure-time waveforms based on physics models
2. **Propagation** — applies transmission loss, time delay, and geometric effects
3. **Platform Noise Injection** — adds balloon-specific noise sources
4. **Sensor Processing** — applies AMBA-1 frequency response, ADC quantization, noise floor
5. **Detection** — spectral analysis, SNR computation, threshold comparison
6. **Network Localization** — TDOA multilateration, bearing fusion, error ellipses
7. **Mission Evaluation** — MOE/MOP computation across Monte Carlo trials
8. **Output** — plots, tables, serialized results

### Design Principles

- **Modularity**: Each stage is callable independently with explicit inputs/outputs
- **No hidden state**: All parameters flow through function arguments or configuration structs
- **Fail-fast**: Invalid configurations are rejected at stage entry with descriptive errors
- **Vectorization**: Array operations preferred over loops (MATLAB idiom)
- **Reproducibility**: Random seeds are configurable for Monte Carlo repeatability

## Components and Interfaces

### Source Model (`source/`)

```matlab
function waveform = generate_source(source_config)
% GENERATE_SOURCE Produces a pressure-time waveform for a configured source type.
%
% Input:
%   source_config (struct):
%     .type         - string: 'explosion'|'supersonic'|'rocket'|'microbarom'|'volcano'|'earthquake'
%     .params       - struct with type-specific physical parameters
%     .sample_rate  - scalar Hz (default 100, range 10-1000)
%     .duration     - scalar seconds
%
% Output:
%   waveform (struct):
%     .pressure     - [1 x N] double, Pascals
%     .time         - [1 x N] double, seconds
%     .sample_rate  - scalar Hz
%     .source_type  - string
%     .params       - struct (copy of input params for traceability)
%     .metadata     - struct with generation timestamp, model version
```

**Source-specific parameter structs:**

| Source Type | Required Parameters | Units |
|-------------|-------------------|-------|
| explosion | `.yield_kg` (TNT-equiv) | kg |
| supersonic | `.mach`, `.cross_section_area` | dimensionless, m² |
| rocket | `.mass_flow_rate`, `.exit_velocity`, `.nozzle_diameter` | kg/s, m/s, m |
| microbarom | `.wave_height`, `.wave_period` | m, s |
| volcano | `.vent_diameter`, `.eruption_rate`, `.eruption_type` | m, m³/s, 'tremor'\|'explosive' |
| earthquake | `.vertical_ground_velocity` | m/s |

### Propagation Model (`propagation/`)

```matlab
function propagated = propagate_signal(waveform, prop_config, atm_profile)
% PROPAGATE_SIGNAL Computes transmission loss and time delay for source-to-receiver path.
%
% Input:
%   waveform      - struct from generate_source
%   prop_config   - struct:
%     .source_pos       - [lat, lon, alt] or [x, y, alt] in km
%     .receiver_pos     - [lat, lon, alt] or [x, y, alt] in km
%     .method           - 'ray_trace'|'parabolic_equation'|'auto' (auto selects by frequency)
%     .reference_range  - scalar km (default 1)
%   atm_profile   - struct (see Atmospheric_Profile data model)
%
% Output:
%   propagated (struct):
%     .pressure         - [1 x N] double, Pascals (attenuated)
%     .time             - [1 x N] double, seconds (shifted by time-of-flight)
%     .time_of_flight   - scalar seconds
%     .transmission_loss_dB - scalar dB
%     .arrival_azimuth  - scalar degrees (0-360)
%     .arrival_elevation - scalar degrees
%     .slant_range      - scalar km
%     .method_used      - string
%     .shadow_zones     - struct array of range-azimuth intervals
%     .caustic_zones    - struct array of range-azimuth intervals
```

### Sensor Model (`sensor/`)

```matlab
function sensor_output = apply_sensor(incident_signal, sensor_config)
% APPLY_SENSOR Models AMBA-1 sensor response including filtering, noise, ADC, and clipping.
%
% Input:
%   incident_signal - struct with .pressure [1xN] and .time [1xN]
%   sensor_config   - struct:
%     .freq_low       - scalar Hz (default 0.05)
%     .freq_high      - scalar Hz (default 20)
%     .filter_order   - scalar (default 2, Butterworth)
%     .noise_floor_Pa - scalar (default 0.002)
%     .dynamic_range_dB - scalar (default 100)
%     .sample_rate    - scalar Hz (default 100)
%     .adc_bits       - scalar (default 24)
%     .num_channels   - scalar (default 3)
%     .triad_spacing  - scalar meters (inter-element spacing)
%
% Output:
%   sensor_output (struct):
%     .pressure_filtered - [3 x N] double, Pascals (per channel)
%     .time              - [1 x N] double, seconds
%     .snr_dB            - scalar (output SNR)
%     .noise_psd         - scalar Pa²/Hz (total noise PSD)
%     .clipped           - logical (true if saturation occurred)
%     .telemetry_rate_kbps - scalar
```

### Platform Model (`platform/`)

```matlab
function platform_output = apply_platform_effects(incident_signal, platform_config, atm_profile)
% APPLY_PLATFORM_EFFECTS Adds platform noise and enforces SWaP-C constraints.
%
% Input:
%   incident_signal  - struct with .pressure and .time
%   platform_config  - struct:
%     .type            - 'zero_pressure'|'super_pressure'
%     .altitude_km     - scalar (15-30)
%     .position        - [lat, lon] or [x, y] in km
%     .pendulum_freq   - scalar Hz (0.20-0.25)
%     .pendulum_amp    - scalar Pa (default 0.003)
%     .wind_noise_rms  - scalar Pa (default 0.005)
%     .spin_freq       - scalar Hz (0.01-0.1)
%     .spin_amp        - scalar Pa (default ≤ 0.002)
%     .payload_mass_kg - scalar (max 2.4)
%     .power_nominal_W - scalar (max 4.5)
%     .power_peak_W    - scalar (max 18)
%     .station_keep_radius_km - scalar (super_pressure only)
%
% Output:
%   platform_output (struct):
%     .pressure_with_noise - [1 x N] double, Pascals
%     .platform_noise      - [1 x N] double, Pascals (composite)
%     .time                - [1 x N] double, seconds
%     .position_history    - [M x 2] double, km (drift trajectory)
```

### Network Model (`network/`)

```matlab
function network_result = compute_network_localization(detections, network_config, atm_profile)
% COMPUTE_NETWORK_LOCALIZATION Performs TDOA and bearing-based source localization.
%
% Input:
%   detections      - struct array (one per platform) with .time_of_arrival, .bearing, .snr_dB
%   network_config  - struct:
%     .topology       - 'hub_spoke'|'mesh'|'swarm'
%     .platforms      - struct array with .position, .type, .sensor_config
%     .max_error_km   - scalar (localization failure threshold)
%     .sound_speed_uncertainty_km_s - scalar
%
% Output:
%   network_result (struct):
%     .source_estimate     - [lat, lon] or [x, y] km
%     .error_ellipse       - struct: .semi_major_km, .semi_minor_km, .orientation_deg
%     .tdoa_matrix         - [P x P] double, seconds
%     .bearings            - [P x 1] double, degrees
%     .localization_success - logical
%     .method_used         - 'tdoa_multilateration'|'bearing_intersection'|'bearing_only'
```

### Detection Pipeline (`detection/`)

```matlab
function detection_result = run_detection(sensor_output, detection_config)
% RUN_DETECTION Performs spectral analysis and threshold detection.
%
% Input:
%   sensor_output    - struct from apply_sensor
%   detection_config - struct:
%     .threshold_dB      - scalar (0-40)
%     .bands_of_interest - [B x 2] double, Hz (each row = [f_low, f_high])
%     .fft_window_length - scalar samples (≥1024)
%     .fft_overlap_pct   - scalar (0-75)
%
% Output:
%   detection_result (struct):
%     .detected          - logical
%     .events            - struct array: .timestamp, .band, .snr_dB, .peak_psd
%     .max_snr_dB        - scalar
%     .max_snr_band      - [1 x 2] Hz
%     .psd               - struct: .values [1xF], .frequencies [1xF]
```

### Mission Evaluator (`evaluation/`)

```matlab
function metrics = evaluate_mission(scenario_results, eval_config)
% EVALUATE_MISSION Computes MOE and MOP across Monte Carlo trials.
%
% Input:
%   scenario_results - struct array (one per trial)
%   eval_config      - struct:
%     .num_trials          - scalar (100-10000)
%     .accuracy_threshold_km - scalar
%     .min_platforms       - scalar
%     .reference_spectra   - struct (source type library for P_CI)
%     .cost_params         - struct: .capital, .sustainment_per_day, .mtbf_days, .service_life_days
%
% Output:
%   metrics (struct):
%     .P_d                 - scalar (0-1) with .ci_95 [lower, upper]
%     .P_CI                - scalar (0-1)
%     .area_coverage_km2_hr - scalar
%     .T_L_seconds         - scalar
%     .bearing_accuracy_rms_deg - scalar
%     .min_detectable_Pa   - scalar
%     .network_availability - scalar (0-1)
%     .cost_per_detection  - scalar (monetary units)
%     .cost_per_day_coverage - scalar (monetary units)
```

### Cross-Cue Interface (`crosscue/`)

```matlab
function cue_msg = generate_cross_cue(detection_event, cue_config)
% GENERATE_CROSS_CUE Creates a cross-cue message from an infrasound detection.

function directed_result = apply_cross_cue(incoming_cue, sensor_output, detection_config)
% APPLY_CROSS_CUE Applies directed search within cued sector and time window.
```

### Serialization (`io/`)

```matlab
function save_waveform(waveform, filepath)
% SAVE_WAVEFORM Serializes waveform to binary format with metadata header.

function waveform = load_waveform(filepath)
% LOAD_WAVEFORM Deserializes waveform from binary file.

function save_scenario(scenario_config, filepath)
% SAVE_SCENARIO Serializes scenario config to human-readable JSON.

function scenario_config = load_scenario(filepath)
% LOAD_SCENARIO Deserializes scenario config from JSON file.
```

## Data Models

### Atmospheric_Profile

```matlab
% Atmospheric_Profile struct
atm_profile.source        = 'ECMWF'|'NCEP'|'HWM'|'NRLMSISE';  % data product
atm_profile.altitude_km   = [1 x A] double;  % 0 to ≥80 km, resolution ≤1 km
atm_profile.temperature_K = [1 x A] double;  % Kelvin at each altitude
atm_profile.wind_speed_ms = [1 x A] double;  % effective wind speed m/s
atm_profile.wind_dir_deg  = [1 x A] double;  % wind direction degrees
atm_profile.density_kgm3  = [1 x A] double;  % air density kg/m³
atm_profile.pressure_Pa   = [1 x A] double;  % atmospheric pressure Pa
atm_profile.humidity_pct  = [1 x A] double;  % relative humidity %
atm_profile.region        = struct('lat_range', [a b], 'lon_range', [c d]);
atm_profile.time_period   = struct('start', datetime, 'end', datetime);
atm_profile.version       = string;  % data product version identifier
```

### Scenario_Configuration

```matlab
% Scenario configuration top-level struct
scenario.sources        = struct array;  % each element is a source_config + position + onset_time
scenario.platforms      = struct array;  % each element is platform_config + sensor_config
scenario.atmosphere     = atm_profile;
scenario.detection      = detection_config;
scenario.network        = network_config;
scenario.evaluation     = eval_config;
scenario.output_dir     = string;
scenario.batch_id       = string;
scenario.random_seed    = uint32;
scenario.format_version = string;  % serialization format version
```

### Waveform_File (Binary Format)

```
Header (fixed structure):
  - format_version    : uint32 (4 bytes)
  - source_type       : char[64] (64 bytes, null-padded)
  - sample_rate_hz    : float64 (8 bytes)
  - num_samples       : uint64 (8 bytes)
  - pressure_unit     : char[16] (16 bytes, "Pa" null-padded)
  - num_params        : uint32 (4 bytes)
  
Parameter Block (variable):
  - For each parameter: name char[32] + value float64 (40 bytes each)

Data Block:
  - pressure_values   : float64[num_samples] (8 bytes each, IEEE 754 double)
```

### Detection_Event

```matlab
% Detection event struct
event.timestamp        = double;  % seconds from scenario start
event.band             = [f_low, f_high];  % Hz
event.snr_dB           = double;
event.peak_psd         = double;  % Pa²/Hz
event.platform_id      = string;
event.source_id        = string;  % matched source (if known)
```

### Cross_Cue_Message

```matlab
% Cross-cue message struct
cue.bearing_deg        = double;  % degrees true north (0-360)
cue.event_time_utc     = datetime;
cue.confidence         = double;  % probability 0.0-1.0
cue.modality           = 'EOIR'|'RF'|'satellite'|'infrasound';
cue.bearing_uncertainty_deg = double;  % 1-sigma
cue.latency_s          = double;  % processing + comms delay
```

### Localization_Result

```matlab
% Localization result struct
loc.source_position    = [x, y];  % km or [lat, lon]
loc.error_ellipse      = struct('semi_major_km', double, ...
                                'semi_minor_km', double, ...
                                'orientation_deg', double);
loc.success            = logical;
loc.method             = string;
loc.num_platforms      = uint32;
loc.tdoa_residual      = double;  % seconds RMS
```

### Mission_Metrics

```matlab
% Mission evaluation metrics struct
metrics.P_d                    = double;  % probability of detection
metrics.P_d_ci95               = [lower, upper];  % 95% confidence interval
metrics.P_CI                   = double;  % probability of correct identification
metrics.area_coverage_km2_hr   = double;
metrics.T_L_seconds            = double;  % time to localize
metrics.bearing_accuracy_rms   = double;  % degrees
metrics.min_detectable_Pa      = double;
metrics.network_availability   = double;  % fraction
metrics.cost_per_detection     = double;
metrics.cost_per_day_coverage  = double;
metrics.total_lifecycle_cost   = double;
```

