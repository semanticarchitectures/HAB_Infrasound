--- / inclusion: always / ---

Prompt: what are the best models for infrasound and acoustic propogation through the atmosphere, including the stratosphere, and what are the best models for human and naturally generated infrasound?


Response:

# Infrasound Source & Propagation Modeling Guidelines

## Domain Overview

This project models atmospheric infrasound for high-altitude balloon (HAB) missions. The domain is split into two concerns:

- **Propagation Engineering** — how sound travels through the stratospheric duct.
- **Source Modeling** — the pressure-time signature of a target emitter.

## Atmospheric Inputs

All propagation models require high-fidelity atmospheric profiles. Use these data sources:

- Lower atmosphere: ECMWF or NCEP reanalysis products.
- Upper stratosphere (winds): HWM (Horizontal Wind Model).
- Upper stratosphere (temperature/density): NRLMSISE.

When writing code that ingests atmospheric data, always document which product and resolution is assumed.

## Propagation Model Selection

Choose the propagation approach based on frequency regime and computational budget:

| Regime | Model Type | Reference Implementations | Use When |
|--------|-----------|--------------------------|----------|
| High-frequency (>0.5 Hz) | Ray-tracing (eikonal approximation) | NCPA Ray Tracer, GeoAc | Rapid long-range simulation; shadow/caustic zone prediction |
| Low-frequency (<0.5 Hz) | Parabolic Equation (PE) / Full-waveform | NCPA PE, infraGA/GeoAc PE module | Diffraction, waveguide leakage, sub-audible propagation |
| Full coupling (seismic-acoustic) | FDTD / Spectral Element | SPECFEM3D | High-fidelity 3D regional grids (computationally expensive) |

### Rules

- Default to ray-tracing for initial feasibility studies and range estimation.
- Switch to PE when wavelengths approach or exceed atmospheric structure sizes.
- Document the frequency validity bounds of any propagation routine.
- Never mix ray-tracing results with PE results without explicit justification of the crossover frequency.

## Source Models

### Anthropogenic Sources

| Source Type | Model | Key Physics | Scaling Parameter |
|------------|-------|-------------|-------------------|
| Explosions / blasts | Friedlander Equation (Kinney-Graham) | Overpressure spike → exponential decay → negative phase | TNT-equivalent yield via Sachs Scaling |
| Supersonic vehicles | Whitham's F-Function | N-wave dual-impulse signature | Mach number, vehicle geometry |
| Rocket launches | Eldred's Distributed Source Model | Moving line source; peak at 0.5–2 Hz | Mass-flow rate, exit velocity, nozzle diameter |

### Natural Sources

| Source Type | Model | Key Physics | Coupling |
|------------|-------|-------------|----------|
| Microbaroms (ocean) | Longuet-Higgins theory (Ardhuin et al.) | Standing wave nonlinear interaction; 0.1–0.3 Hz continuous | WaveWatch III ocean wave model |
| Volcanic eruptions | Helmholtz Resonator (tremor) / Acoustic Monopole-Dipole (explosive) | Gas mass exiting nozzle or cavity resonance | Vent geometry, eruption rate |
| Earthquakes / tsunamis | Rayleigh-Wave-to-Acoustic Coupling | Epicentral (ground → air) and secondary (surface wave → topography → acoustic) | Vertical ground velocity as boundary condition |

### Rules

- Always specify the source model by name in code comments and documentation.
- Parameterize sources by their physical scaling variables (yield, Mach, mass-flow, etc.) — never hard-code spectral shapes.
- Microbaroms define the baseline noise floor; include them in any SNR calculation for stratospheric sensors.
- For explosion sources, apply Sachs Scaling when adjusting from sea-level references to stratospheric altitude/density.

## Implementation Conventions

- Use SI units throughout (Pascals for pressure, meters for distance, seconds for time, Hz for frequency).
- Represent pressure-time histories as arrays with explicit sample rate metadata.
- Spectral representations use power spectral density (Pa²/Hz).
- Label all plots with source model name, propagation method, and atmospheric profile version.
- Keep propagation code and source-signature code in separate modules; combine only at the simulation orchestration layer.
- When implementing in MATLAB or Python, prefer vectorized operations over loops for spectral and spatial grid computations.

## Terminology

Use these terms consistently:

- **Shadow zone** — region where no direct ray paths arrive.
- **Caustic zone** — region of tightly converging rays with amplified pressure.
- **Stratospheric duct** — the waveguide formed by temperature/wind gradients that traps infrasound.
- **N-wave** — the characteristic double-shock pressure signature of supersonic sources.
- **Microbarom** — continuous low-frequency ocean-generated infrasound (0.1–0.3 Hz).
