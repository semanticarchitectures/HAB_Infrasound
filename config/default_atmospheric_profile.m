function atm_profile = default_atmospheric_profile()
% DEFAULT_ATMOSPHERIC_PROFILE Returns a template Atmospheric_Profile struct
% with all required fields defined per the system design specification.
%
% The default profile provides a simplified standard atmosphere from 0 to 80 km
% at 1 km resolution using approximate ISA (International Standard Atmosphere)
% values. Replace with actual ECMWF/NCEP/HWM/NRLMSISE data for real simulations.
%
% Output:
%   atm_profile (struct):
%     .source        - string: data product identifier
%     .altitude_km   - [1 x A] double, altitude grid (0 to 80 km)
%     .temperature_K - [1 x A] double, temperature at each altitude
%     .wind_speed_ms - [1 x A] double, effective wind speed (m/s)
%     .wind_dir_deg  - [1 x A] double, wind direction (degrees)
%     .density_kgm3  - [1 x A] double, air density (kg/m^3)
%     .pressure_Pa   - [1 x A] double, atmospheric pressure (Pa)
%     .humidity_pct  - [1 x A] double, relative humidity (%)
%     .region        - struct with .lat_range, .lon_range
%     .time_period   - struct with .start, .end (datetime)
%     .version       - string, data product version identifier

    % Altitude grid: 0 to 80 km at 1 km resolution
    atm_profile.source = 'NRLMSISE';
    atm_profile.altitude_km = 0:1:80;  % [1 x 81]
    A = length(atm_profile.altitude_km);

    % Simplified temperature profile (ISA approximation)
    % Troposphere: lapse rate -6.5 K/km from 288 K at sea level
    % Tropopause: ~216 K constant (11-20 km)
    % Stratosphere: warming to ~270 K at 50 km
    % Mesosphere: cooling to ~190 K at 80 km
    alt = atm_profile.altitude_km;
    T = zeros(1, A);
    for i = 1:A
        z = alt(i);
        if z <= 11
            T(i) = 288.15 - 6.5 * z;
        elseif z <= 20
            T(i) = 216.65;
        elseif z <= 32
            T(i) = 216.65 + 1.0 * (z - 20);
        elseif z <= 47
            T(i) = 228.65 + 2.8 * (z - 32);
        elseif z <= 51
            T(i) = 270.65;
        elseif z <= 71
            T(i) = 270.65 - 2.8 * (z - 51);
        else
            T(i) = 214.65 - 2.0 * (z - 71);
        end
    end
    atm_profile.temperature_K = T;

    % Wind speed: simplified jet stream profile with stratospheric polar vortex
    % Peak around 10-12 km (jet stream ~30 m/s) and 50-60 km (strat ~40 m/s)
    wind = 5 + 25 * exp(-((alt - 11) / 4).^2) + 35 * exp(-((alt - 55) / 10).^2);
    atm_profile.wind_speed_ms = wind;

    % Wind direction: predominantly westerly (270 deg) with some variation
    atm_profile.wind_dir_deg = 270 * ones(1, A) + 10 * sin(2 * pi * alt / 40);

    % Pressure: barometric formula approximation
    P = 101325 * exp(-alt / 7.4);  % scale height ~7.4 km
    atm_profile.pressure_Pa = P;

    % Density from ideal gas law: rho = P / (R * T), R_air = 287.05 J/(kg*K)
    R_air = 287.05;
    atm_profile.density_kgm3 = P ./ (R_air * T);

    % Humidity: decreases rapidly with altitude, negligible above tropopause
    humidity = max(0, 50 * exp(-alt / 3));
    atm_profile.humidity_pct = humidity;

    % Region: default global coverage placeholder
    atm_profile.region.lat_range = [-90, 90];
    atm_profile.region.lon_range = [-180, 180];

    % Time period: placeholder with current time
    atm_profile.time_period.start = datetime('now');
    atm_profile.time_period.end = datetime('now') + hours(6);

    % Version identifier
    atm_profile.version = '1.0-template';

end
