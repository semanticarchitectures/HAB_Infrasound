# HAB Infrasound Simulation

A modular MATLAB pipeline for end-to-end stratospheric infrasound simulation, supporting mission engineering trade studies for high-altitude balloon (HAB) sensor networks.

## Overview

This system models the complete signal chain from physics-based infrasound source generation, through atmospheric propagation, platform noise injection, sensor response, detection processing, multi-platform network localization, and mission effectiveness evaluation.

Key capabilities:
- **6 source models**: Explosion (Friedlander), supersonic (Whitham F-Function), rocket (Eldred), microbarom (Longuet-Higgins), volcano (Helmholtz/Monopole-Dipole), earthquake (Rayleigh-wave coupling)
- **Dual propagation methods**: Ray-tracing (>0.5 Hz) and Parabolic Equation (<0.5 Hz) with automatic method selection
- **AMBA-1 sensor model**: Butterworth bandpass (0.05–20 Hz), 24-bit ADC, 0.002 Pa noise floor, 100 dB dynamic range
- **Platform dynamics**: Pendulum motion, wind noise, rotational spin, SWaP-C constraint enforcement
- **Network localization**: TDOA multilateration (≥3 platforms), bearing intersection (2 platforms), error ellipses
- **Architecture trade studies**: Hub-and-spoke, swarm, and high-end mesh topologies (2–20 platforms)
- **Monte Carlo evaluation**: Detection probability, localization accuracy, coverage, cost metrics

## Project Structure

```
HAB Infrasound/
├── source/          # Infrasound source signal generators
├── propagation/     # Atmospheric propagation models
├── sensor/          # AMBA-1 sensor response model
├── platform/        # HAB platform noise and dynamics
├── network/         # Multi-platform localization
├── detection/       # Signal processing and detection pipeline
├── evaluation/      # Mission effectiveness metrics (MOE/MOP)
├── crosscue/        # Cross-cueing interface
├── io/              # Serialization (waveform binary, scenario JSON)
├── output/          # Visualization and reporting
├── config/          # Configuration and validation utilities
├── tests/           # Unit and integration tests
└── .kiro/           # Spec-driven development artifacts
```

## Requirements

- MATLAB R2020b or later
- Signal Processing Toolbox (for `butter`, `filter`)
- Statistics and Machine Learning Toolbox (for `betainv` in confidence intervals)

## Quick Start

```matlab
% Add all project directories to path
addpath(genpath(pwd));

% Run all tests
results = runtests('tests');
disp(results);

% Generate a default scenario configuration
config = default_config();

% Generate an explosion source waveform
source_config.type = 'explosion';
source_config.params.yield_kg = 1000;
source_config.sample_rate = 100;
source_config.duration = 60;
waveform = generate_source(source_config);

% Plot the waveform
plot(waveform.time, waveform.pressure);
xlabel('Time (s)'); ylabel('Pressure (Pa)');
title('Explosion Source Waveform (1000 kg TNT-eq)');
```

## Architecture

The simulation follows a sequential pipeline with strict unidirectional data flow:

1. **Source Generation** → pressure-time waveforms
2. **Propagation** → transmission loss, time delay, geometric effects
3. **Platform Noise** → balloon-specific noise injection
4. **Sensor Processing** → AMBA-1 frequency response, ADC, noise floor
5. **Detection** → spectral analysis, SNR, threshold comparison
6. **Network Localization** → TDOA multilateration, bearing fusion
7. **Mission Evaluation** → MOE/MOP metrics across Monte Carlo trials
8. **Output** → plots, tables, serialized results

## Design Principles

- **Module-per-file**: Each physical domain is an isolated function
- **Struct-based data passing**: Lightweight, transparent, no OOP overhead
- **SI units throughout**: Pascals, seconds, Hz, km
- **Configuration-driven**: Scenarios defined as nested structs (serializable to JSON)
- **Fail-fast validation**: Invalid configs rejected at stage entry with descriptive errors
- **Vectorized computation**: Array operations preferred over loops

## Testing

```matlab
% Run all tests
addpath(genpath(pwd));
results = runtests('tests');

% Run a specific test file
results = runtests('tests/test_source_model.m');
results = runtests('tests/test_propagation_model.m');
results = runtests('tests/test_network_model.m');
```

## License

Proprietary. All rights reserved.
