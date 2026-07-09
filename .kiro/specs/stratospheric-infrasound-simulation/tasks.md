# Implementation Plan: Stratospheric Infrasound Simulation

## Overview

This plan implements a modular MATLAB pipeline for end-to-end stratospheric infrasound simulation. The architecture follows a module-per-file design with struct-based data passing, sequential pipeline orchestration, and configuration-driven execution. Tasks are ordered so each stage builds on prior stages, culminating in full scenario orchestration and visualization.

## Tasks

- [x] 1. Set up project structure and core data models
  - [x] 1.1 Create directory structure and define core data model structs
    - Create top-level directories: `source/`, `propagation/`, `sensor/`, `platform/`, `network/`, `detection/`, `evaluation/`, `crosscue/`, `io/`, `config/`, `tests/`, `output/`
    - Create `config/default_config.m` returning a default Scenario_Configuration struct with all fields defined per design
    - Create `config/default_atmospheric_profile.m` returning a template Atmospheric_Profile struct
    - Create `config/validate_config.m` that validates all required fields and types in a scenario configuration struct
    - _Requirements: 8.1, 8.2, 8.3, 8.8_

  - [x] 1.2 Create input validation utilities
    - Create `config/validate_source_config.m` that checks source-type-specific parameter validity (e.g., yield > 0, Mach > 1.0, non-negative mass-flow)
    - Create `config/validate_platform_config.m` that enforces SWaP-C constraints (mass ≤ 2.4 kg, power limits, altitude 15–30 km)
    - Create `config/validate_detection_config.m` that checks threshold range 0–40 dB, FFT window ≥ 1024, overlap 0–75%
    - _Requirements: 1.9, 4.9, 8.4_

- [x] 2. Implement Source Model
  - [x] 2.1 Implement explosion source using Friedlander Equation
    - Create `source/generate_explosion.m` implementing Friedlander Equation with Kinney-Graham parameters
    - Apply Sachs Scaling for altitude-adjusted overpressure
    - Model peak overpressure followed by exponential decay and negative-phase undershoot
    - Input: source_config struct with `.yield_kg`; Output: waveform struct with `.pressure`, `.time`, `.sample_rate`, `.source_type`, `.params`, `.metadata`
    - _Requirements: 1.1, 1.7, 1.8_

  - [x] 2.2 Implement supersonic vehicle source using Whitham's F-Function
    - Create `source/generate_supersonic.m` producing N-wave dual-impulse signature
    - Duration scales inversely with Mach number
    - Input: source_config with `.mach`, `.cross_section_area`
    - _Requirements: 1.2, 1.7, 1.8_

  - [x] 2.3 Implement rocket launch source using Eldred's Distributed Source Model
    - Create `source/generate_rocket.m` producing continuous waveform with ≥90% power in 0.5–2 Hz band
    - Input: source_config with `.mass_flow_rate`, `.exit_velocity`, `.nozzle_diameter`
    - _Requirements: 1.3, 1.7, 1.8_

  - [x] 2.4 Implement microbarom source using Longuet-Higgins theory
    - Create `source/generate_microbarom.m` producing narrowband 0.1–0.3 Hz waveform with 3 dB bandwidth ≤ 0.1 Hz
    - Input: source_config with `.wave_height`, `.wave_period`
    - _Requirements: 1.4, 1.7, 1.8_

  - [x] 2.5 Implement volcanic eruption source
    - Create `source/generate_volcano.m` with Helmholtz Resonator model for tremor and Acoustic Monopole-Dipole model for explosive events
    - Model selection controlled by `.eruption_type` parameter ('tremor' or 'explosive')
    - Input: source_config with `.vent_diameter`, `.eruption_rate`, `.eruption_type`
    - _Requirements: 1.5, 1.7, 1.8_

  - [x] 2.6 Implement earthquake source using Rayleigh-Wave-to-Acoustic Coupling
    - Create `source/generate_earthquake.m` producing waveform with spectral content below 1 Hz
    - Input: source_config with `.vertical_ground_velocity`
    - _Requirements: 1.6, 1.7, 1.8_

  - [x] 2.7 Implement source dispatcher and parameter validation
    - Create `source/generate_source.m` as the top-level dispatcher that selects source sub-function based on `.type` field
    - Validate all input parameters; reject invalid configurations with descriptive error (negative yield, Mach ≤ 1.0, etc.)
    - Ensure output waveform struct contains explicit sample rate metadata and SI units
    - _Requirements: 1.7, 1.8, 1.9_

  - [x] 2.8 Write unit tests for Source Model
    - Create `tests/test_source_model.m` testing each source type with known parameters
    - Verify explosion waveform has Friedlander shape (peak + decay + negative phase)
    - Verify supersonic N-wave duration inversely scales with Mach
    - Verify rocket power concentration ≥90% in 0.5–2 Hz
    - Verify microbarom bandwidth ≤ 0.1 Hz within 0.1–0.3 Hz band
    - Verify parameter validation rejects invalid inputs with errors
    - _Requirements: 1.1–1.9_

- [x] 3. Implement Propagation Model
  - [x] 3.1 Implement ray-tracing propagation for frequencies > 0.5 Hz
    - Create `propagation/propagate_ray_trace.m` computing transmission loss (dB), arrival geometry (azimuth, elevation, slant range)
    - Implement eikonal approximation for ray path computation
    - Accept Atmospheric_Profile and source/receiver positions
    - _Requirements: 2.1, 2.3, 2.10_

  - [x] 3.2 Implement parabolic equation propagation for frequencies < 0.5 Hz
    - Create `propagation/propagate_parabolic_eq.m` computing transmission loss accounting for diffraction and waveguide leakage
    - _Requirements: 2.2, 2.3, 2.10_

  - [x] 3.3 Implement geometric attenuation and atmospheric absorption
    - Create `propagation/compute_attenuation.m` with inverse-distance pressure decay from configurable reference range (default 1 km)
    - Add frequency-dependent classical and rotational absorption using temperature, humidity, and pressure from Atmospheric_Profile
    - _Requirements: 2.4, 2.5_

  - [x] 3.4 Implement time-of-flight computation
    - Create `propagation/compute_time_of_flight.m` computing delay via numerical integration of effective sound speed profile
    - Resolution of 0.1 seconds or finer
    - _Requirements: 2.6_

  - [x] 3.5 Implement shadow zone and caustic zone identification
    - Create `propagation/identify_zones.m` that outputs shadow and caustic zone boundaries as range-azimuth intervals
    - _Requirements: 2.7_

  - [x] 3.6 Implement stratospheric duct trapping model
    - Create `propagation/model_stratospheric_duct.m` computing duct-captured ray paths for 15–30 km altitude band
    - Duct-captured paths must show transmission loss ≥10 dB lower than free-field geometric spreading at same range
    - _Requirements: 2.8_

  - [x] 3.7 Implement propagation dispatcher with method auto-selection
    - Create `propagation/propagate_signal.m` as top-level function selecting ray-trace or PE based on signal frequency content (or 'auto' mode)
    - Record crossover frequency and max discontinuity when both methods used in same scenario
    - Support propagation ranges from 1 km to 4000 km
    - _Requirements: 2.9, 2.10_

  - [x] 3.8 Write unit tests for Propagation Model
    - Create `tests/test_propagation_model.m`
    - Verify transmission loss increases with range
    - Verify time-of-flight scales correctly with distance and effective sound speed
    - Verify duct-captured paths show ≥10 dB advantage over free-field
    - Verify method auto-selection (ray-trace for >0.5 Hz, PE for <0.5 Hz)
    - _Requirements: 2.1–2.10_

- [ ] 4. Checkpoint - Ensure source and propagation tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [x] 5. Implement Platform Model
  - [x] 5.1 Implement platform noise generation
    - Create `platform/generate_platform_noise.m` producing:
      - Pendulum motion noise: periodic at configurable 0.20–0.25 Hz, amplitude 0.003 Pa
      - Wind-induced noise: 1/f spectral slope, RMS 0.005 Pa over 0.01–20 Hz
      - Rotational spin noise: periodic at configurable 0.01–0.1 Hz, amplitude ≤ 0.002 Pa
    - Combine all noise sources into composite time series at sensor sampling rate
    - _Requirements: 4.1, 4.2, 4.7, 4.8_

  - [x] 5.2 Implement platform drift and station-keeping models
    - For zero-pressure: model passive drift trajectory from ambient wind fields in Atmospheric_Profile
    - For super-pressure: model station-keeping within configurable radius from center point
    - _Requirements: 4.5, 4.6_

  - [x] 5.3 Implement SWaP-C constraint enforcement and platform dispatcher
    - Create `platform/apply_platform_effects.m` as top-level function
    - Validate SWaP-C: max payload 2.4 kg, nominal power 4.5 W, peak power 18 W, thermal down to -65°C
    - Reject configuration if payload mass exceeds constraint with descriptive error
    - Add composite platform noise to incident acoustic signal
    - Output: platform_output struct with `.pressure_with_noise`, `.platform_noise`, `.time`, `.position_history`
    - _Requirements: 4.3, 4.4, 4.9_

  - [x] 5.4 Write unit tests for Platform Model
    - Create `tests/test_platform_model.m`
    - Verify pendulum noise frequency matches configured value
    - Verify wind noise has 1/f spectral slope
    - Verify SWaP-C violations are rejected
    - Verify composite noise adds correctly to incident signal
    - _Requirements: 4.1–4.9_

- [x] 6. Implement Sensor Model
  - [x] 6.1 Implement AMBA-1 frequency response and filtering
    - Create `sensor/apply_sensor.m` implementing 2nd-order Butterworth bandpass (0.05–20 Hz)
    - Achieve ≥12 dB/octave roll-off outside passband
    - Model three-element micro-barometer triad with configurable inter-element spacing
    - _Requirements: 3.1, 3.8_

  - [x] 6.2 Implement noise floor, ADC quantization, and dynamic range
    - Model electronic thermal noise as white Gaussian with PSD of (0.002)² Pa²/Hz
    - Model 24-bit ADC at 100 Hz with quantization noise (uniform, amplitude = LSB pressure resolution)
    - Model 100 dB dynamic range with saturation at 200 Pa (clamp output at threshold)
    - Compute 3-channel telemetry rate of 7.2 kbps
    - _Requirements: 3.2, 3.3, 3.4, 3.5, 3.7_

  - [x] 6.3 Implement SNR computation
    - Compute output SNR in dB comparing filtered signal power to total noise power (electronic + quantization + platform noise) within sensor passband
    - _Requirements: 3.6_

  - [x] 6.4 Write unit tests for Sensor Model
    - Create `tests/test_sensor_model.m`
    - Verify Butterworth filter cutoffs and roll-off rate
    - Verify noise floor PSD level
    - Verify clipping at 200 Pa saturation
    - Verify SNR computation correctness with known input
    - _Requirements: 3.1–3.8_

- [x] 7. Implement Detection Pipeline
  - [x] 7.1 Implement spectral analysis and SNR-based detection
    - Create `detection/run_detection.m` implementing FFT-based PSD computation
    - Configurable window length (≥1024 samples), overlap (0–75%), frequency resolution (0.001–1.0 Hz)
    - Support full sensor bandwidth 0.05–20 Hz
    - Accept one or more frequency bands of interest ([f_low, f_high] pairs)
    - _Requirements: 6.1, 6.2, 6.5, 6.7_

  - [x] 7.2 Implement detection threshold logic and event recording
    - Declare detection when SNR exceeds configurable threshold (0–40 dB) in any band of interest
    - Record detection events: timestamp (resolved to FFT hop interval), band limits, SNR, peak PSD
    - Report non-detection with max observed SNR and band when no threshold exceeded
    - Compute in-band signal power vs noise power from Sensor_Model noise floor PSD
    - _Requirements: 6.3, 6.4, 6.6, 6.8_

  - [x] 7.3 Write unit tests for Detection Pipeline
    - Create `tests/test_detection_pipeline.m`
    - Verify detection declared when known signal exceeds threshold
    - Verify non-detection reported when signal below threshold
    - Verify PSD frequency resolution matches fs / window_length
    - _Requirements: 6.1–6.8_

- [ ] 8. Checkpoint - Ensure sensor, platform, and detection tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [x] 9. Implement Network Model
  - [x] 9.1 Implement TDOA computation and multilateration
    - Create `network/compute_tdoa.m` computing TDOA values between all platform pairs with timing resolution of 10 ms (at 100 Hz sampling)
    - Create `network/multilaterate.m` performing TDOA-based source localization when ≥3 platforms detect the event
    - Compute per-path effective sound speed from Atmospheric_Profile for each source-to-receiver path
    - Output source location estimate in geographic coordinates (km)
    - _Requirements: 5.1, 5.2, 5.6_

  - [x] 9.2 Implement bearing estimation and bearing intersection
    - Create `network/compute_bearing.m` computing direction-of-arrival from three-element triad geometry (azimuth 0–360 degrees from true north)
    - Implement bearing intersection for exactly 2-platform detections with crossing angle ≥15 degrees
    - Report azimuth bearings only when <3 platforms detect
    - _Requirements: 5.3, 5.5, 5.9_

  - [x] 9.3 Implement localization error ellipses and failure handling
    - Compute error ellipses from platform geometry (GDOP), timing uncertainty (SNR-based), and propagation model uncertainty (configurable sound speed uncertainty)
    - Report localization as failed if multilateration diverges or error ellipse exceeds configurable threshold
    - Fall back to bearing-only reporting on failure
    - _Requirements: 5.7, 5.8_

  - [x] 9.4 Implement network topology configurations
    - Create `network/compute_network_localization.m` as top-level dispatcher
    - Support hub-and-spoke, uniform mesh, and swarm topologies
    - Configure platform count (2–20), positions in geographic coordinates
    - Hub-and-spoke: spokes as zero-pressure (TDOA tripwire), hubs as super-pressure (characterization), configurable spoke-to-hub ratio ≥2
    - Swarm: all zero-pressure, identical sensor/platform params, minimum 4 platforms
    - High-end: all super-pressure with full AMBA-1 suite
    - _Requirements: 5.4, 10.2, 10.3, 10.7_

  - [x] 9.5 Write unit tests for Network Model
    - Create `tests/test_network_model.m`
    - Verify TDOA values match expected delays for known geometry
    - Verify multilateration converges to correct source position for 3+ platforms
    - Verify bearing intersection works for 2-platform case with sufficient crossing angle
    - Verify failure fallback when error ellipse exceeds threshold
    - _Requirements: 5.1–5.9_

- [ ] 10. Implement Mission Evaluator
  - [x] 10.1 Implement detection probability and confidence intervals
    - Create `evaluation/evaluate_mission.m` as top-level function
    - Compute P_d as fraction of Monte Carlo trials (100–10000) where detection threshold exceeded
    - Report 95% confidence interval for P_d
    - _Requirements: 7.1_

  - [ ] 10.2 Implement classification, coverage, and localization metrics
    - Compute P_CI via spectral signature matching against configurable reference spectra library
    - Compute area coverage rate (km²/hr) as area where ≥1 platform achieves min SNR for reference source
    - Compute time to localize (T_L) from event onset to geolocated estimate within accuracy threshold
    - Compute bearing accuracy as RMS angular error across all trials
    - Compute minimum detectable pressure via binary search across source amplitude
    - Compute network availability accounting for platform MTBF and service life
    - _Requirements: 7.2, 7.3, 7.4, 7.5, 7.6, 7.7_

  - [ ] 10.3 Implement cost metrics and trade study support
    - Compute cost-per-detection (total lifecycle cost / successful detections)
    - Compute cost-per-day-of-coverage (total lifecycle cost / days of minimum coverage)
    - Compute total constellation lifecycle cost: (capital × quantity) + (sustainment/day × duration × quantity) + (capital × expected_replacements)
    - Accept platform lifecycle parameters: capital cost, sustainment/day, MTBF, service life
    - _Requirements: 10.4, 10.5, 10.6_

  - [ ] 10.4 Write unit tests for Mission Evaluator
    - Create `tests/test_mission_evaluator.m`
    - Verify P_d computation with known detection/non-detection ratios
    - Verify cost formula correctness with hand-computed examples
    - Verify confidence interval width decreases with more trials
    - _Requirements: 7.1–7.7, 10.4–10.6_

- [ ] 11. Implement Cross-Cueing Interface
  - [ ] 11.1 Implement cross-cue message generation
    - Create `crosscue/generate_cross_cue.m` producing cue message with bearing (degrees true north), detection time (UTC), confidence (0.0–1.0 from SNR)
    - Model configurable cross-cue latency (processing + communication delay in seconds)
    - _Requirements: 12.1, 12.2_

  - [ ] 11.2 Implement incoming cross-cue handling and directed search
    - Create `crosscue/apply_cross_cue.m` accepting external cue (bearing, time, modality, bearing uncertainty)
    - Apply detection processing within configurable azimuth sector and time window centered on cue
    - Reduce detection threshold within cued sector by configurable factor
    - Record cue-miss if no signal exceeds reduced threshold; resume omnidirectional processing
    - _Requirements: 12.3, 12.4, 12.5_

  - [ ] 11.3 Implement cross-cue effectiveness metrics
    - Extend `evaluation/evaluate_mission.m` to compute difference in P_d and T_L between cross-cueing-enabled and infrasound-only operation
    - Compute cue-conversion rate (fraction of cues resulting in confirmed acoustic detection)
    - _Requirements: 12.6, 12.7_

  - [ ] 11.4 Write unit tests for Cross-Cueing Interface
    - Create `tests/test_crosscue.m`
    - Verify cue message format and confidence derivation from SNR
    - Verify directed search reduces threshold and constrains processing to cued sector
    - Verify cue-miss recorded when no signal present in cued window
    - _Requirements: 12.1–12.7_

- [ ] 12. Checkpoint - Ensure network, evaluation, and cross-cue tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 13. Implement Serialization and I/O
  - [ ] 13.1 Implement waveform binary serialization
    - Create `io/save_waveform.m` serializing pressure-time waveforms to binary format per Waveform_File spec in design
    - Write header: format_version (uint32), source_type (char[64]), sample_rate (float64), num_samples (uint64), pressure_unit (char[16]), num_params (uint32)
    - Write parameter block: name (char[32]) + value (float64) for each source parameter
    - Write data block: IEEE 754 double-precision pressure values
    - _Requirements: 11.1, 11.7_

  - [ ] 13.2 Implement waveform deserialization and round-trip verification
    - Create `io/load_waveform.m` deserializing binary waveform file back to struct with identical fields
    - Guarantee per-sample relative error ≤ IEEE 754 double-precision machine epsilon (2^-52)
    - Reject missing, corrupt, or invalid files with descriptive error without modifying system state
    - _Requirements: 11.2, 11.3, 11.6_

  - [ ] 13.3 Implement scenario configuration JSON serialization
    - Create `io/save_scenario.m` serializing scenario config to human-readable JSON (using `jsonencode`)
    - Preserve all source params, platform configs, atmospheric profile references, evaluation criteria
    - Include format version identifier
    - _Requirements: 11.4, 11.7_

  - [ ] 13.4 Implement scenario configuration JSON deserialization
    - Create `io/load_scenario.m` deserializing JSON back to scenario struct
    - Guarantee string/integer fields byte-identical, floating-point fields equal within machine epsilon
    - Reject invalid or corrupt files with descriptive error
    - _Requirements: 11.5, 11.6_

  - [ ] 13.5 Write unit tests for Serialization
    - Create `tests/test_serialization.m`
    - Round-trip test: generate waveform → save → load → compare (per-sample within machine epsilon)
    - Round-trip test: create config → save → load → compare all fields
    - Verify error handling for missing/corrupt files
    - _Requirements: 11.1–11.7_

- [ ] 14. Implement Simulation Engine Orchestrator
  - [ ] 14.1 Implement sequential pipeline execution
    - Create `run_simulation.m` as top-level orchestrator executing the full pipeline:
      1. Source generation for each configured source
      2. Propagation to each platform
      3. Platform noise injection
      4. Sensor filtering
      5. Detection processing
      6. Network localization
      7. Mission evaluation
    - Each stage consumes only outputs of prior stages
    - Produce time-domain waveform outputs at each platform with timestamps from scenario start
    - _Requirements: 8.4, 8.5, 8.8_

  - [ ] 14.2 Implement batch execution and Monte Carlo support
    - Support batch execution of multiple scenarios (≥2, no upper limit)
    - Support configurable random seeds for reproducibility
    - Execute sequentially (with parallel where supported by MATLAB runtime)
    - _Requirements: 8.7_

  - [ ] 14.3 Implement error handling and fail-safe execution
    - If any pipeline stage encounters an error (invalid config, numerical divergence, missing data): halt current scenario, report stage and error, proceed to next scenario in batch
    - _Requirements: 8.9_

  - [ ] 14.4 Implement architecture trade study comparative execution
    - Support ≥2 architecture configurations with differing platform counts (2–100), sensor capabilities, and cost profiles in same scenario
    - Compute all MOE/MOP metrics independently for each architecture under identical source and atmospheric conditions
    - Produce comparative summary output with side-by-side tabular format
    - _Requirements: 10.1, 10.8_

  - [ ] 14.5 Write integration tests for Simulation Engine
    - Create `tests/test_simulation_engine.m`
    - Run a minimal end-to-end scenario (single source, single platform) and verify pipeline completes
    - Verify batch execution with 2 scenarios
    - Verify error in one scenario does not halt batch execution of remaining scenarios
    - _Requirements: 8.4, 8.7, 8.9_

- [ ] 15. Implement Output and Visualization
  - [ ] 15.1 Implement time-domain and frequency-domain plots
    - Create `output/plot_time_domain.m` producing pressure subplots per platform (x: "Time (s)", y: "Pressure (Pa)")
    - Create `output/plot_frequency_response.m` producing sensor frequency response curve (log freq axis: "Frequency (Hz)", y: "Sensitivity (dB)")
    - Label all plots with source model name, propagation method, and Atmospheric_Profile version
    - _Requirements: 9.1, 9.2, 9.4_

  - [ ] 15.2 Implement network geometry and localization visualization
    - Create `output/plot_network_geometry.m` showing platform positions, source positions, detection ranges, and error ellipses
    - Axes labeled in km, legend identifying each platform and source
    - _Requirements: 9.3_

  - [ ] 15.3 Implement detection and mission evaluation summaries
    - Create `output/generate_detection_summary.m` producing tabular summary: source event, detecting platforms, arrival times, SNR, detection outcome
    - Non-detecting platforms listed with max observed SNR; non-detection rows show "not detected" with max SNR
    - Create `output/generate_mission_summary.m` reporting all MOE/MOP values with units and scenario identifiers
    - _Requirements: 9.5, 9.6, 9.7_

  - [ ] 15.4 Implement file output and spectral analysis plots
    - Create `output/plot_psd.m` producing spectral analysis plots labeled with source model, propagation method, atmospheric profile version
    - Save all plots and summaries to configurable output directory (in addition to interactive display)
    - _Requirements: 8.6, 9.4, 9.8_

  - [ ] 15.5 Write integration tests for Output and Visualization
    - Create `tests/test_output.m`
    - Verify plot functions execute without error on sample data
    - Verify summary tables contain required columns and formatting
    - Verify files are saved to specified output directory
    - _Requirements: 9.1–9.8_

- [ ] 16. Final checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped for faster MVP
- Each task references specific requirements for traceability
- Checkpoints ensure incremental validation after major pipeline sections
- The implementation uses MATLAB with vectorized operations, struct-based data passing, and module-per-file architecture
- All units are SI (Pascals, seconds, Hz, km) throughout
- No OOP overhead — use structs for data containers as specified in design
- Random seeds are configurable for Monte Carlo reproducibility

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2"] },
    { "id": 2, "tasks": ["2.1", "2.2", "2.3", "2.4", "2.5", "2.6"] },
    { "id": 3, "tasks": ["2.7", "3.1", "3.2", "3.3", "3.4", "3.5", "3.6"] },
    { "id": 4, "tasks": ["2.8", "3.7"] },
    { "id": 5, "tasks": ["3.8", "5.1", "5.2"] },
    { "id": 6, "tasks": ["5.3", "6.1"] },
    { "id": 7, "tasks": ["5.4", "6.2", "6.3"] },
    { "id": 8, "tasks": ["6.4", "7.1"] },
    { "id": 9, "tasks": ["7.2"] },
    { "id": 10, "tasks": ["7.3", "9.1", "9.2"] },
    { "id": 11, "tasks": ["9.3", "9.4"] },
    { "id": 12, "tasks": ["9.5", "10.1"] },
    { "id": 13, "tasks": ["10.2", "10.3"] },
    { "id": 14, "tasks": ["10.4", "11.1", "11.2"] },
    { "id": 15, "tasks": ["11.3", "11.4", "13.1", "13.3"] },
    { "id": 16, "tasks": ["13.2", "13.4"] },
    { "id": 17, "tasks": ["13.5", "14.1"] },
    { "id": 18, "tasks": ["14.2", "14.3"] },
    { "id": 19, "tasks": ["14.4"] },
    { "id": 20, "tasks": ["14.5", "15.1", "15.2"] },
    { "id": 21, "tasks": ["15.3", "15.4"] },
    { "id": 22, "tasks": ["15.5"] }
  ]
}
```
