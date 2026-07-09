function result = validate_detection_config(detection_config)
% VALIDATE_DETECTION_CONFIG Validates detection pipeline configuration parameters.
% Checks threshold range, FFT window length, overlap percentage, and bands of interest.
%
% Input:
%   detection_config (struct): A detection configuration struct with fields:
%     .threshold_dB      - scalar (0-40 dB)
%     .fft_window_length - scalar samples (>=1024)
%     .fft_overlap_pct   - scalar (0-75%)
%     .bands_of_interest - [B x 2] double, Hz (each row = [f_low, f_high])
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
    if ~isstruct(detection_config)
        add_error('detection_config must be a struct.');
        return;
    end

    %% Validate threshold_dB (0-40 dB)
    if ~isfield(detection_config, 'threshold_dB')
        add_error('detection_config missing required field: threshold_dB');
    elseif ~isnumeric(detection_config.threshold_dB) || ~isscalar(detection_config.threshold_dB)
        add_error('detection_config.threshold_dB must be a numeric scalar.');
    elseif detection_config.threshold_dB < 0 || detection_config.threshold_dB > 40
        add_error(sprintf('detection_config.threshold_dB must be in [0, 40] dB. Got %.2f.', ...
            detection_config.threshold_dB));
    end

    %% Validate fft_window_length (>=1024 samples)
    if ~isfield(detection_config, 'fft_window_length')
        add_error('detection_config missing required field: fft_window_length');
    elseif ~isnumeric(detection_config.fft_window_length) || ~isscalar(detection_config.fft_window_length)
        add_error('detection_config.fft_window_length must be a numeric scalar.');
    elseif detection_config.fft_window_length < 1024
        add_error(sprintf('detection_config.fft_window_length must be >= 1024 samples. Got %d.', ...
            detection_config.fft_window_length));
    elseif detection_config.fft_window_length ~= floor(detection_config.fft_window_length)
        add_error('detection_config.fft_window_length must be an integer.');
    end

    %% Validate fft_overlap_pct (0-75%)
    if ~isfield(detection_config, 'fft_overlap_pct')
        add_error('detection_config missing required field: fft_overlap_pct');
    elseif ~isnumeric(detection_config.fft_overlap_pct) || ~isscalar(detection_config.fft_overlap_pct)
        add_error('detection_config.fft_overlap_pct must be a numeric scalar.');
    elseif detection_config.fft_overlap_pct < 0 || detection_config.fft_overlap_pct > 75
        add_error(sprintf('detection_config.fft_overlap_pct must be in [0, 75]%%. Got %.2f.', ...
            detection_config.fft_overlap_pct));
    end

    %% Validate bands_of_interest ([B x 2], all in [0.05, 20] Hz)
    if ~isfield(detection_config, 'bands_of_interest')
        add_error('detection_config missing required field: bands_of_interest');
    elseif ~isnumeric(detection_config.bands_of_interest)
        add_error('detection_config.bands_of_interest must be a numeric matrix.');
    elseif size(detection_config.bands_of_interest, 2) ~= 2
        add_error('detection_config.bands_of_interest must be a [B x 2] matrix.');
    else
        bands = detection_config.bands_of_interest;
        if any(bands(:) < 0.05) || any(bands(:) > 20)
            add_error('detection_config.bands_of_interest values must be in [0.05, 20] Hz.');
        end
        % Check that f_low < f_high for each band
        for b = 1:size(bands, 1)
            if bands(b, 1) >= bands(b, 2)
                add_error(sprintf('bands_of_interest row %d: f_low (%.4f) must be < f_high (%.4f).', ...
                    b, bands(b, 1), bands(b, 2)));
            end
        end
    end

    %% Validate frequency resolution constraint
    % frequency_resolution = fs / window_length must be in [0.001, 1.0] Hz
    % Default fs = 100 Hz
    if isfield(detection_config, 'fft_window_length') && isnumeric(detection_config.fft_window_length) ...
            && isscalar(detection_config.fft_window_length) && detection_config.fft_window_length > 0
        fs = 100;  % Default sensor sampling rate
        freq_res = fs / detection_config.fft_window_length;
        if freq_res < 0.001
            add_error(sprintf('Frequency resolution (fs/window_length = %.6f Hz) must be >= 0.001 Hz. Reduce window length.', ...
                freq_res));
        elseif freq_res > 1.0
            add_error(sprintf('Frequency resolution (fs/window_length = %.4f Hz) must be <= 1.0 Hz. Increase window length.', ...
                freq_res));
        end
    end

end
