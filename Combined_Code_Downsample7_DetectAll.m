%% ============================================================================
%  COMBINED PIPELINE: PREPROCESSING + EVENT DETECTION
%  ----------------------------------------------------------------------------
%  Combines and streamlines:
%      Downsample_EMG_V7_copy.m  (preprocessing -> CSV exports)
%      breath14.m                (Plethysmograph event detection)
%      GCAMP_Eleni.m             (GCAMP event detection)
%      EMG_Detect.m              (EMG event detection)
%
%  Two-stage pipeline:
%     Stage A  - Preprocesses raw TDT data (filtering, fitting, z-score,
%                smoothing) and exports CSVs/figures.
%     Stage B  - Runs peak/valley detection, waveform extraction, alignment,
%                and feature extraction on any subset of the three signals
%                (Breath / GCAMP / EMG).  Each detection writes its own
%                BreathData.csv (feature table) and WaveformData.csv (waves)
%                plus figures into a dedicated subfolder.
%
%  At startup the user can:
%     - Run the FULL pipeline (Stage A then Stage B), or
%     - Skip Stage A and run DETECTION ONLY on previously-exported CSVs.
%
%  All original behaviours, defaults, prompts, and outputs are preserved.
% ============================================================================

%% SECTION 0: CLOSE EXISTING AND CLEAR WORKSPACE
clear all
close all
clc

%% SECTION 1: PIPELINE MODE SELECTION
modeStr = '';
while ~ismember(lower(strtrim(modeStr)), {'1','2','full','detect'})
    fprintf('\n--- Combined Pipeline ---\n');
    fprintf('  1) FULL pipeline:  preprocess raw TDT data + run detections\n');
    fprintf('  2) DETECTION only: load existing CSVs and run detections\n');
    modeStr = input('Enter 1 or 2 (or "stop" to terminate): ', 's');
    if strcmpi(strtrim(modeStr), 'stop')
        fprintf('Process terminated by user.\n');
        return;
    end
end
runFullPipeline = ismember(lower(strtrim(modeStr)), {'1','full'});

%% ============================================================================
%  ============   STAGE A : PREPROCESSING (raw TDT -> CSVs)   =================
%  ============   from Downsample_EMG_V7_copy.m              =================
%  ============================================================================
if runFullPipeline

    %% SECTION 2: Search and Set Directory to "TDTbin2mat"
    parentDir = uigetdir(pwd, 'Select the parent directory to search for "TDTbin2mat"');
    if parentDir == 0
        fprintf('No directory selected. Process terminated by user.\n');
        return;
    end

    targetDirName = 'TDTbin2mat';
    allDirs = genpath(parentDir);
    dirList = strsplit(allDirs, pathsep);

    targetDirPath = '';
    for i = 1:length(dirList)
        if contains(dirList{i}, targetDirName)
            targetDirPath = dirList{i};
            break;
        end
    end

    if isempty(targetDirPath)
        fprintf('Directory "%s" not found within the selected parent directory.\n', targetDirName);
        return;
    else
        addpath(targetDirPath);
        fprintf('Directory "%s" added to the MATLAB path.\n', targetDirPath);
    end

    %% SECTION 3: LOAD DATA
    while true
        blockpath = uigetdir(pwd, 'Select the directory to load (or cancel to terminate)');
        if blockpath == 0
            fprintf('Process terminated by user.\n');
            return;
        end

        tevFiles = dir(fullfile(blockpath, '*.tev'));
        if isempty(tevFiles)
            fprintf('No .tev files found in the directory "%s". Please select a different directory.\n', blockpath);
            continue;
        end

        if exist(blockpath, 'dir') == 7
            data = TDTbin2mat(blockpath);
            fprintf('Directory "%s" loaded successfully.\n', blockpath);
            disp('Loaded data:');
            disp(data);
            save('loadedData.mat', 'data');
            break;
        else
            fprintf('Directory "%s" does not exist. Please try again.\n', blockpath);
        end
    end

    %% SECTION 4: TIME WINDOW + STREAM VARS + FITTING (with restart loop)

    % Stream variable names defined ONCE so the preview below can use them.
    % NOTE: channel names from the TDT file can be found in the
    % "StoresListing" output structure.
    GCAMP  = 'x465A';
    ISOS   = 'x415A';
    EMG    = 'EMGG';
    BREATH = 'Wav1';

    while true
        %% SECTION 4a: PREVIEW RAW SIGNALS (full recording, locked time axis)
        % Plot every raw stream over the entire recording so the user can
        % pick start/stop times from what they see.  X-axes are linked, so
        % zooming or panning one panel scrolls all four together.
        raw_d465_full   = data.streams.(GCAMP).data;
        raw_d415_full   = data.streams.(ISOS).data;
        raw_plethy_full = data.streams.(BREATH).data;
        raw_EMG_full    = data.streams.(EMG).data;

        fs_GCAMP_full  = data.streams.(GCAMP).fs;
        fs_ISOS_full   = data.streams.(ISOS).fs;
        fs_BREATH_full = data.streams.(BREATH).fs;
        fs_EMG_full    = data.streams.(EMG).fs;

        t_d465_full   = (0:length(raw_d465_full)-1)   / fs_GCAMP_full;
        t_d415_full   = (0:length(raw_d415_full)-1)   / fs_ISOS_full;
        t_plethy_full = (0:length(raw_plethy_full)-1) / fs_BREATH_full;
        t_EMG_full    = (0:length(raw_EMG_full)-1)    / fs_EMG_full;

        fig_preview = figure('Name', 'Raw Signal Preview - Full Recording');

        ax_p1 = subplot(4,1,1);
        plot(t_d465_full, raw_d465_full, 'g');
        ylabel('GCAMP (465)'); grid on;
        title('Full recording - use this preview to choose start/stop times below (zoom/pan to inspect)');

        ax_p2 = subplot(4,1,2);
        plot(t_d415_full, raw_d415_full, 'b');
        ylabel('ISOS (415)'); grid on;

        ax_p3 = subplot(4,1,3);
        plot(t_plethy_full, raw_plethy_full, 'r');
        ylabel('Plethy'); grid on;

        ax_p4 = subplot(4,1,4);
        plot(t_EMG_full, raw_EMG_full, 'k');
        ylabel('EMG'); xlabel('Time (s)'); grid on;

        linkaxes([ax_p1 ax_p2 ax_p3 ax_p4], 'x');
        xlim(ax_p1, [0, max([t_d465_full(end), t_d415_full(end), ...
                             t_plethy_full(end), t_EMG_full(end)])]);
        drawnow;

        %% SECTION 4b: Input Time Window for Analysis
        stopTerm = 'stop';

        while true
            startInput = input('\nEnter the start time (or type "stop" to terminate): ', 's');
            if strcmpi(startInput, stopTerm)
                fprintf('\n\nProcess terminated by user.\n');
                return;
            end
            start = str2double(startInput);
            if isnan(start)
                fprintf('\n\nInvalid input. Please enter a numeric value.\n');
                continue;
            end

            stopInput = input('\nEnter the stop time (or type "stop" to terminate): ', 's');
            if strcmpi(stopInput, stopTerm)
                fprintf('\n\nProcess terminated by user.\n');
                return;
            end
            stop = str2double(stopInput);
            if isnan(stop)
                fprintf('\n\nInvalid input. Please enter a numeric value.\n');
                continue;
            end

            t = stop - start;
            if t <= 0
                fprintf('\n\nInvalid time range. Stop time must be greater than start time.\n');
                continue;
            end

            fitInput = input('\nEnter the fit time (default is 5, or type "stop" to terminate): ', 's');
            if strcmpi(fitInput, stopTerm)
                fprintf('\n\nProcess terminated by user.\n');
                return;
            end
            fit = str2double(fitInput);
            if isnan(fit) || isempty(fitInput)
                fit = 5;
            end

            fprintf('\n\nStart: %d\n', start);
            fprintf('Stop: %d\n', stop);
            fprintf('Fit: %d\n', fit);
            fprintf('T: %d\n', t);
            break;
        end

        %% SECTION 4c: Select Analysis Duration
        fs_full = data.streams.(GCAMP).fs;
        fs       = fs_full;
        time_full = (1:t*fs)./fs;
        time      = time_full;     % no downsample (kept for clarity)

        %% SECTION 4d: Select Analysis Window
        d465_full   = data.streams.(GCAMP).data(start*fs_full+1:stop*fs_full);
        d415_full   = data.streams.(ISOS).data(start*fs_full+1:stop*fs_full);
        plethy_full = data.streams.(BREATH).data(start*fs_full+1:stop*fs_full);
        EMG_full    = data.streams.(EMG).data(start*fs_full+1:stop*fs_full);
        EMG_full2   = abs(EMG_full' * 20);

        %% SECTION 4e: Down-sample / smooth
        d465   = movmean(d465_full,   10);
        d415   = movmean(d415_full,   10);
        plethy = movmean(plethy_full, 2);
        dEMG   = movmean(EMG_full2,   20);

        %% Plot EMG + Plethy (raw inspection)
        figure
        plot(time, dEMG, 'b'); hold on
        plot(time, plethy, 'r')
        plot(time, EMG_full, 'g')
        ylabel('EMG / Plethy Signal'); xlabel('Time (s)');
        title('Raw EMG, Plethy and unfiltered EMG');

        %% SECTION 4f: GCAMP signal filter with ISOS
        bls  = polyfit(d415, movmin(d465, fit*fs), 1);
        Yfit = bls(1).*d415 + bls(2);
        Ydff = 100*(d465 - Yfit)./Yfit;

        %% SECTION 4g: Signals figure to check fitting
        while true
            figure
            plot(time, Yfit, 'k'); hold on
            plot(time, d465, 'r')
            plot(time, Ydff, 'g')
            plot(time, d415, 'b')
            xlabel('Time (s)'); ylabel('dF/F')
            legend('Fitted Baseline (Yfit)', 'Raw gCAMP (d465)', ...
                   'Normalised \DeltaF/F (Ydff)', 'Raw ISOS (d415)')

            restartInput = input('\nDo you want to redefine start and stop times? (y/n): ', 's');
            if strcmpi(restartInput, 'y')
                fprintf('\nRestarting time-window selection...\n');
                clear start stop t fit startInput stopInput fitInput
                close all
                break;
            elseif strcmpi(restartInput, 'n')
                break;
            else
                fprintf('\nInvalid input. Please enter "y" or "n".\n');
            end
        end

        if strcmpi(restartInput, 'n')
            break;
        end
    end

    %% SECTION 5: Z-SCORE
    baseline_mean = mean(Ydff);
    baseline_std  = std(Ydff);

    user_mean = input(sprintf('Input the mean value or press Enter to use default of %.4f: ', baseline_mean), 's');
    if isempty(user_mean)
        user_mean = baseline_mean;
    else
        user_mean = str2double(user_mean);
    end

    user_std = input(sprintf('Input the standard deviation value or press Enter to use default of %.4f: ', baseline_std), 's');
    if isempty(user_std)
        user_std = baseline_std;
    else
        user_std = str2double(user_std);
    end

    z_Ydff = zeros(1, length(Ydff));
    for k6 = 1:length(Ydff)
        z_Ydff(k6) = (Ydff(k6) - user_mean) / user_std;
    end

    %% SECTION 5b: Z-score summary stats
    Z_score    = mean(z_Ydff);
    dff_zspan  = range(z_Ydff);

    %% SECTION 6: SMOOTHING
    movmean_breath        = movmedian(plethy, 10);
    flip_movmean_breath   = movmedian(plethy, 10);
    flip_movmean_breath2  = plethy;

    figure
    plot(time, plethy, 'b'); hold on
    plot(time, flip_movmean_breath2, 'm')
    ylabel('Plethysmograph Signal'); xlabel('Time (s)')
    legend('Original Plethysmograph Signal', 'Smoothed Plethysmograph Signal');

    movmean_dff = movmean(z_Ydff, 20);
    dff  = double(movmean_dff);
    dff2 = smoothdata(dff, 50);

    %% SECTION 7: EXPORT CSVs
    exportDir = uigetdir(pwd, 'Select Directory to Export Files');
    if exportDir == 0
        fprintf('No directory selected. Process terminated by user.\n');
        return;
    end

    figuresDir = fullfile(exportDir, 'figures');
    if ~exist(figuresDir, 'dir')
        mkdir(figuresDir);
    end

    Time_TF     = time';
    LC_TF       = dff2';
    Raw_LC      = Ydff';
    Plethys_TF  = flip_movmean_breath2';
    EMG_TF      = dEMG;                          % already column from EMG_full2
    RawMetrics  = [time; dff2; Ydff; flip_movmean_breath2]';

    csvwrite(fullfile(exportDir, 'EMG_TF.csv'),     dEMG);
    csvwrite(fullfile(exportDir, 'LC_TF.csv'),      LC_TF);
    csvwrite(fullfile(exportDir, 'Time_TF.csv'),    Time_TF);
    csvwrite(fullfile(exportDir, 'Raw_LC.csv'),     Raw_LC);
    csvwrite(fullfile(exportDir, 'Plethys_TF.csv'), Plethys_TF);
    csvwrite(fullfile(exportDir, 'RawMetrics.csv'), RawMetrics);
    csvwrite(fullfile(exportDir, 'fs.csv'),         fs);
    csvwrite(fullfile(exportDir, 'mean.csv'),       baseline_mean);
    csvwrite(fullfile(exportDir, 'SD.csv'),         baseline_std);

    fprintf(['Matrices saved as "EMG_TF.csv", "LC_TF.csv", "Time_TF.csv", ' ...
             '"Raw_LC.csv", "Plethys_TF.csv", "RawMetrics.csv", "fs.csv", ' ...
             '"mean.csv", "SD.csv" in directory "%s".\n'], exportDir);

    %% SECTION 8: SAVE PREPROCESSING FIGURES
    fig1 = figure;
    plot(time, Yfit, 'k'); hold on
    plot(time, d465, 'r'); plot(time, Ydff, 'g'); plot(time, d415, 'b')
    xlabel('Time (s)'); ylabel('dF/F')
    legend('Fitted Baseline (Yfit)', 'Raw gCAMP (d465)', ...
           'Normalised \DeltaF/F (Ydff)', 'Raw ISOS (d415)')
    figFilePath1 = fullfile(figuresDir, 'Signal_Fitting');
    saveas(fig1, [figFilePath1, '.fig']);
    saveas(fig1, [figFilePath1, '.pdf']);
    close(fig1);

    fig2 = figure;
    plot(time, plethy, 'b'); hold on
    plot(time, flip_movmean_breath2, 'm')
    ylabel('Plethysmograph Signal'); xlabel('Time (s)')
    legend('Original Plethysmograph Signal', 'Smoothed Plethysmograph Signal')
    figFilePath2 = fullfile(figuresDir, 'Plethysmograph_Signal');
    saveas(fig2, [figFilePath2, '.fig']);
    saveas(fig2, [figFilePath2, '.pdf']);
    close(fig2);

    fig3 = figure;
    plot(time, dff2, 'k'); hold on
    plot(time, Ydff, 'g')
    xlabel('Time (s)'); ylabel('dF/F')
    legend('Smoothed Signal (dff2)', 'Raw Normalised Signal (Ydff)')
    figFilePath3 = fullfile(figuresDir, 'Smoothed_Signal');
    saveas(fig3, [figFilePath3, '.fig']);
    saveas(fig3, [figFilePath3, '.pdf']);
    close(fig3);

    fig4 = figure;
    plot(time, dEMG, 'k'); hold on
    plot(time, plethy, 'g')
    xlabel('Time (s)'); ylabel('EMG / Plethy')
    legend('Smoothed EMG', 'Raw Plethy')
    figFilePath4 = fullfile(figuresDir, 'Smoothed_EMG_Pleth');
    saveas(fig4, [figFilePath4, '.fig']);
    saveas(fig4, [figFilePath4, '.pdf']);
    close(fig4);

    fprintf('Figures saved as MATLAB .fig and .pdf in directory "%s".\n', figuresDir);

    %% SECTION 9: README
    readmeFilePath = fullfile(exportDir, 'README.txt');
    fileID = fopen(readmeFilePath, 'w');
    if fileID == -1
        fprintf('Failed to create README file. Process terminated.\n');
        return;
    end
    fprintf(fileID, 'Recorded Values:\n\n');
    fprintf(fileID, 'Start Time: %d\n', start);
    fprintf(fileID, 'Stop Time: %d\n', stop);
    fprintf(fileID, 'Fit Time: %d\n', fit);
    fprintf(fileID, '\nExport Directory: %s\n', exportDir);
    fprintf(fileID, 'Downsample Value: %d\n', fs_full / fs);
    fprintf(fileID, 'Smoothing Value: %d\n', 50);
    fclose(fileID);
    fprintf('Values recorded in "%s".\n', readmeFilePath);

    %% Plot EMG (final inspection)
    figure
    plot(time, dEMG, 'b')
    ylabel('EMG Signal'); xlabel('Time (s)');
    title('Smoothed EMG');

    % --- Variables forwarded to Stage B (already defined above) ---
    %     Time_TF, LC_TF, Plethys_TF, EMG_TF  : column-vector signals
    %     fs                                  : sample rate (Hz)
    %     exportDir                           : root output directory
    detection_fs = fs;

else
    %% ========================================================================
    %  ============   STAGE A' : LOAD EXISTING CSVS (detection-only)  =========
    %  ========================================================================
    requiredFiles = {'LC_TF.csv', 'Plethys_TF.csv', 'RawMetrics.csv', ...
                     'Raw_LC.csv', 'SD.csv', 'Time_TF.csv', 'fs.csv', ...
                     'mean.csv', 'EMG_TF.csv'};

    selectedDir = uigetdir(pwd, 'Select directory containing the preprocessing CSVs');
    if selectedDir == 0
        fprintf('No directory selected. Process terminated by user.\n');
        return;
    end

    dirContents = dir(fullfile(selectedDir, '*.csv'));
    csvFiles    = {dirContents.name};
    missingFiles = setdiff(requiredFiles, csvFiles);

    if ~isempty(missingFiles)
        fprintf('The selected directory is missing the following required CSV files:\n');
        disp(missingFiles);
        fprintf('Process terminated.\n');
        return;
    end

    cd(selectedDir);
    fprintf('Current directory set to: %s\n', selectedDir);

    % Load each CSV as a column-vector named after the file (matches breath14.m
    % convention, which does NOT transpose).  Detection function below handles
    % either orientation defensively.
    Time_TF    = readmatrix(fullfile(selectedDir, 'Time_TF.csv'));
    LC_TF      = readmatrix(fullfile(selectedDir, 'LC_TF.csv'));
    Plethys_TF = readmatrix(fullfile(selectedDir, 'Plethys_TF.csv'));
    EMG_TF     = readmatrix(fullfile(selectedDir, 'EMG_TF.csv'));
    fs_csv     = readmatrix(fullfile(selectedDir, 'fs.csv'));

    if isempty(fs_csv) || ~isfinite(fs_csv(1))
        detection_fs = 101.73;       % fallback used by the original scripts
    else
        detection_fs = fs_csv(1);
    end

    fprintf('CSVs loaded.  Sample rate: %.4f Hz.\n', detection_fs);

    % Use the same root for detection outputs (sub-folders created below)
    exportDir = selectedDir;
end

%% ============================================================================
%  ============   STAGE B : EVENT DETECTION (per-signal)   ====================
%  ============================================================================

%% SECTION 11: SELECT WHICH DETECTIONS TO RUN
fprintf('\n--- Event Detection Selection ---\n');
fprintf('Choose which signals to run event detection on.\n');
selStr = input(['Enter any combination of B (Breath), G (GCAMP), E (EMG), ' ...
                'or A (all) [default A]: '], 's');
if isempty(strtrim(selStr))
    selStr = 'A';
end
selStr  = upper(selStr);
doAll   = contains(selStr, 'A');
doBreath = doAll || contains(selStr, 'B');
doGCAMP  = doAll || contains(selStr, 'G');
doEMG    = doAll || contains(selStr, 'E');

fprintf('Will run: ');
if doBreath, fprintf('Breath  '); end
if doGCAMP,  fprintf('GCAMP  ');  end
if doEMG,    fprintf('EMG  ');    end
fprintf('\n');

%% SECTIONS 12–14: MULTI-WINDOW EVENT DETECTION LOOP
% -----------------------------------------------------------------------
% Static opts are defined ONCE here (signal labels, smoothing, defaults).
% The detection parameters entered by the user on the first window (b_prom,
% b_height, reject_height, window_length_ms) are captured as return values
% from runEventDetection and fed back in via opts.presetParams on every
% subsequent window, so the user is never re-prompted for them.
%
% Folder layout:
%   exportDir/
%     Window_001/
%       Breath_Detection/   GCAMP_Detection/   EMG_Detection/
%     Window_002/
%       ...
% -----------------------------------------------------------------------

% --- Build static opts structs once (fields that never change) ----------
breathOpts.signalLabel         = 'Breath';
breathOpts.figureSignalName    = 'Breath Signal';
breathOpts.promPromptDefault   = 0.05;
breathOpts.heightPromptDefault = 0.025;
breathOpts.promPromptText      = 'Enter value for breathing prominence (or press Enter to use default of 0.05): ';
breathOpts.heightPromptText    = 'Enter value for breathing height (or press Enter to use default of 0.025): ';
breathOpts.smoothingMode       = 'none';
breathOpts.smoothingWindow     = [];
breathOpts.valleyProminence    = 0.01;
breathOpts.useCustomWindow     = false;
breathOpts.fileFormat          = 'tiff';

gcampOpts.signalLabel         = 'GCAMP';
gcampOpts.figureSignalName    = 'GCAMP Signal';
gcampOpts.promPromptDefault   = 0.6;
gcampOpts.heightPromptDefault = 0.5;
gcampOpts.promPromptText      = 'Enter value for gcamp prominence (or press Enter to use default of 0.5): ';
gcampOpts.heightPromptText    = 'Enter value for gcamp height (or press Enter to use default of 1): ';
gcampOpts.smoothingMode       = 'movmean';
gcampOpts.smoothingWindow     = 20;
gcampOpts.valleyProminence    = 0.5;
gcampOpts.useCustomWindow     = true;
gcampOpts.fileFormat          = 'pdf';

emgOpts.signalLabel            = 'EMG';
emgOpts.figureSignalName       = 'EMG Signal';
emgOpts.promPromptDefault      = 0.6;
emgOpts.heightPromptDefault    = 0.5;
emgOpts.promPromptText         = 'Enter value for EMG prominence (or press Enter to use default of 0.5): ';
emgOpts.heightPromptText       = 'Enter value for EMG height (or press Enter to use default of 1): ';
emgOpts.smoothingMode          = 'movmean';
emgOpts.smoothingWindow        = 2;
emgOpts.valleyProminence       = 0.5;
emgOpts.useCustomWindow        = true;
emgOpts.fileFormat             = 'pdf';
emgOpts.computeMinIntegrated   = true;   % EMG-only extra column in BreathData.csv

% --- Initialise captured-params as empty structs (triggers prompts on
%     first window; filled structs skip prompts on subsequent windows) ---
breathCaptured = struct();
gcampCaptured  = struct();
emgCaptured    = struct();

% --- Show the EMG+Plethy overview once (before entering the loop) ------
if doEMG
    figure
    plot(Time_TF, EMG_TF, 'b'); hold on
    plot(Time_TF, Plethys_TF, 'r')
    ylabel('Signal'); xlabel('Time (s)')
    legend('EMG', 'Plethy'); title('EMG + Plethy (pre-detection)')
end

% --- Collect Stage A preprocessing params (NaN when detection-only) ----
if runFullPipeline
    stageA_preproc_start = start;
    stageA_preproc_stop  = stop;
    stageA_fit           = fit;
    stageA_zscore_mean   = user_mean;
    stageA_zscore_sd     = user_std;
else
    stageA_preproc_start = NaN;
    stageA_preproc_stop  = NaN;
    stageA_fit           = NaN;
    stageA_zscore_mean   = NaN;
    stageA_zscore_sd     = NaN;
end

% params_log accumulates one row per window; written to CSV after the loop
params_log = table();

% --- Main window loop ---------------------------------------------------
windowIdx = 0;
while true
    windowIdx     = windowIdx + 1;
    windowLabel   = sprintf('Window_%03d', windowIdx);
    windowBaseDir = fullfile(exportDir, windowLabel);
    if ~isfolder(windowBaseDir), mkdir(windowBaseDir); end

    fprintf('\n========================================\n');
    fprintf('  %s  (window %d)\n', windowLabel, windowIdx);
    fprintf('========================================\n');

    if doBreath
        fprintf('\n--- Breath Detection — %s ---\n', windowLabel);
        breathDir = fullfile(windowBaseDir, 'Breath_Detection');
        if ~isfolder(breathDir), mkdir(breathDir); end
        breathOpts.presetParams = breathCaptured;
        % Supply the processed EMG envelope so the function can compute the
        % minimum integrated-EMG value within each detected breath cycle.
        % EMG_TF is on the same Time_TF axis as Plethys_TF, so valley-index
        % slicing is used directly — no interpolation required.
        breathOpts.refSignal = EMG_TF(:);
        breathCaptured = runEventDetection( ...
            Plethys_TF, Time_TF, detection_fs, breathDir, breathOpts);
    end

    if doGCAMP
        fprintf('\n--- GCAMP Detection — %s ---\n', windowLabel);
        gcampDir = fullfile(windowBaseDir, 'GCAMP_Detection');
        if ~isfolder(gcampDir), mkdir(gcampDir); end
        gcampOpts.presetParams = gcampCaptured;
        gcampCaptured = runEventDetection( ...
            LC_TF, Time_TF, detection_fs, gcampDir, gcampOpts);
    end

    if doEMG
        fprintf('\n--- EMG Detection — %s ---\n', windowLabel);
        emgDir = fullfile(windowBaseDir, 'EMG_Detection');
        if ~isfolder(emgDir), mkdir(emgDir); end
        emgOpts.presetParams = emgCaptured;
        emgCaptured = runEventDetection( ...
            EMG_TF, Time_TF, detection_fs, emgDir, emgOpts);
    end

    fprintf('\nAll detections saved to: %s\n', windowBaseDir);

    %% --- Log parameters for this window --------------------------------
    % safeGet is defined as a local function at the bottom of this file.

    row_Window             = {windowLabel};
    row_StageA_Start       = stageA_preproc_start;
    row_StageA_Stop        = stageA_preproc_stop;
    row_StageA_Fit         = stageA_fit;
    row_ZScore_Mean        = stageA_zscore_mean;
    row_ZScore_SD          = stageA_zscore_sd;

    row_Breath_Start       = safeGet(breathCaptured, 'start_time_user');
    row_Breath_Stop        = safeGet(breathCaptured, 'stop_time_user');
    row_Breath_Prom        = safeGet(breathCaptured, 'b_prom');
    row_Breath_Height      = safeGet(breathCaptured, 'b_height');
    row_Breath_RejectH     = safeGet(breathCaptured, 'reject_height');

    row_GCAMP_Start        = safeGet(gcampCaptured, 'start_time_user');
    row_GCAMP_Stop         = safeGet(gcampCaptured, 'stop_time_user');
    row_GCAMP_Prom         = safeGet(gcampCaptured, 'b_prom');
    row_GCAMP_Height       = safeGet(gcampCaptured, 'b_height');
    row_GCAMP_RejectH      = safeGet(gcampCaptured, 'reject_height');
    row_GCAMP_WindowMs     = safeGet(gcampCaptured, 'window_length_ms');

    row_EMG_Start          = safeGet(emgCaptured, 'start_time_user');
    row_EMG_Stop           = safeGet(emgCaptured, 'stop_time_user');
    row_EMG_Prom           = safeGet(emgCaptured, 'b_prom');
    row_EMG_Height         = safeGet(emgCaptured, 'b_height');
    row_EMG_RejectH        = safeGet(emgCaptured, 'reject_height');
    row_EMG_WindowMs       = safeGet(emgCaptured, 'window_length_ms');

    new_row = table(row_Window, ...
        row_StageA_Start, row_StageA_Stop, row_StageA_Fit, ...
        row_ZScore_Mean, row_ZScore_SD, ...
        row_Breath_Start, row_Breath_Stop, row_Breath_Prom, ...
        row_Breath_Height, row_Breath_RejectH, ...
        row_GCAMP_Start, row_GCAMP_Stop, row_GCAMP_Prom, ...
        row_GCAMP_Height, row_GCAMP_RejectH, row_GCAMP_WindowMs, ...
        row_EMG_Start, row_EMG_Stop, row_EMG_Prom, ...
        row_EMG_Height, row_EMG_RejectH, row_EMG_WindowMs);

    new_row.Properties.VariableNames = { ...
        'Window', ...
        'StageA_Preproc_Start_s', 'StageA_Preproc_Stop_s', 'StageA_Fit_s', ...
        'ZScore_Mean', 'ZScore_SD', ...
        'Breath_Detect_Start_s', 'Breath_Detect_Stop_s', ...
        'Breath_Prominence', 'Breath_Height', 'Breath_Reject_Height', ...
        'GCAMP_Detect_Start_s', 'GCAMP_Detect_Stop_s', ...
        'GCAMP_Prominence', 'GCAMP_Height', 'GCAMP_Reject_Height', 'GCAMP_Window_ms', ...
        'EMG_Detect_Start_s', 'EMG_Detect_Stop_s', ...
        'EMG_Prominence', 'EMG_Height', 'EMG_Reject_Height', 'EMG_Window_ms'};

    params_log = [params_log; new_row]; %#ok<AGROW>

    % --- Ask whether to add another time window -------------------------
    addWindow = input( ...
        ['\nAdd another detection window using the same parameters? (y/n): '], 's');
    if ~strcmpi(strtrim(addWindow), 'y')
        break;
    end
    fprintf('\nStarting %s — only start/stop times will be re-prompted.\n', ...
            sprintf('Window_%03d', windowIdx + 1));
end

fprintf('\n*** Pipeline complete.  %d window(s) analysed. ***\n', windowIdx);

%% SECTION 15: EXPORT USER-DEFINED PARAMETERS
% One row per detection window.  Stage A preprocessing values are the
% same for every window (NaN in detection-only mode).  Detection params
% for signals that were not run are NaN.  Inf reject_height (no ceiling
% set by user) is written as Inf so the value is unambiguous.
paramsCSV = fullfile(exportDir, 'User_Parameters.csv');
writetable(params_log, paramsCSV);
fprintf('User-defined parameters saved to: %s\n', paramsCSV);


%% ============================================================================
%  ===================  LOCAL FUNCTIONS  ======================================
%  ============================================================================

function v = safeGet(s, field)
% SAFEGET  Return s.(field) if the field exists, NaN otherwise.
% Used to read optional captured-params fields without error when a
% signal was not run (struct is empty) or the field was not set.
    if isfield(s, field)
        v = s.(field);
    else
        v = NaN;
    end
end

function capturedParams = runEventDetection(rawSignal, timeVec, fs_val, outDir, opts)
% RUNEVENTDETECTION  Peak/valley detection, waveform extraction, alignment,
% mean/SD, optional custom-window inspection, and CSV exports for one signal.
%
% Mirrors the algorithms in breath14.m, GCAMP_Eleni.m, and EMG_Detect.m.
% Per-signal differences are configured via the opts struct.
%
% RETURN VALUE
%   capturedParams  struct with fields b_prom, b_height, reject_height, and
%                   (for custom-window signals) window_length_ms.  Pass this
%                   back in via opts.presetParams on a subsequent window run
%                   to skip all parameter prompts and reuse the same settings.

    % Initialise return value immediately so early exits always return a valid
    % struct (with at minimum the params that were captured before the exit).
    capturedParams = struct();

    % --- Standardise orientation: column vectors throughout ---
    rawSignal = rawSignal(:);
    timeVec   = timeVec(:);

    sampling_rate   = fs_val;
    time_per_sample = 1000 / sampling_rate;
    time            = timeVec;
    lctf            = rawSignal;        % "lctf" name preserved for clarity vs originals

    %% --- SECTION 4: Detection Parameters ---------------------------------
    % On first run opts.presetParams is an empty struct → show all prompts.
    % On subsequent windows it contains previously captured values → skip
    % prompts and echo the reused values to the command window instead.
    isRerun = isfield(opts, 'presetParams') && ...
              ~isempty(fieldnames(opts.presetParams));

    if isRerun
        b_prom        = opts.presetParams.b_prom;
        b_height      = opts.presetParams.b_height;
        reject_height = opts.presetParams.reject_height;
        if isinf(reject_height)
            fprintf('  [Reusing %s params]  prominence=%.4f  height=%.4f  reject_height=none\n', ...
                    opts.signalLabel, b_prom, b_height);
        else
            fprintf('  [Reusing %s params]  prominence=%.4f  height=%.4f  reject_height=%.4f\n', ...
                    opts.signalLabel, b_prom, b_height, reject_height);
        end
    else
        user_b_prom = input(opts.promPromptText, 's');
        if isempty(user_b_prom)
            b_prom = opts.promPromptDefault;
        else
            b_prom = str2double(user_b_prom);
        end

        user_b_height = input(opts.heightPromptText, 's');
        if isempty(user_b_height)
            b_height = opts.heightPromptDefault;
        else
            b_height = str2double(user_b_height);
        end

        reject_height_str = input('Enter maximum height for rejecting peaks (or press Enter to skip): ', 's');
        if isempty(reject_height_str)
            reject_height = Inf;
        else
            reject_height = str2double(reject_height_str);
        end
    end

    % Always save the three core params so they survive an early return too.
    capturedParams.b_prom        = b_prom;
    capturedParams.b_height      = b_height;
    capturedParams.reject_height = reject_height;

    %% --- SECTION 5: Window for peak detection ----------------------------
    min_time = min(time);
    max_time = max(time);
    fprintf('The time range is from %.2f to %.2f seconds.\n', min_time, max_time);

    start_time_user = input('Enter the start time for peak detection (in seconds): ');
    stop_time_user  = input('Enter the stop time  for peak detection (in seconds): ');

    if start_time_user < min_time || stop_time_user > max_time || start_time_user >= stop_time_user
        error('Invalid start or stop time. Ensure start < stop and both lie within the time range.');
    end

    start_idx = find(time >= start_time_user, 1);
    stop_idx  = find(time <= stop_time_user,  1, 'last');

    % Always store the detection window so it appears in the params export
    % regardless of whether this is a first run or a re-run.
    capturedParams.start_time_user = start_time_user;
    capturedParams.stop_time_user  = stop_time_user;

    %% --- SECTION 6: Peak / valley detection ------------------------------
    % Apply the per-signal smoothing only for findpeaks (raw signal is kept
    % for measurements and waveform extraction, matching the originals).
    switch lower(opts.smoothingMode)
        case 'movmean'
            smoothed_data = smoothdata(lctf, 'movmean', opts.smoothingWindow);
        case 'none'
            smoothed_data = lctf;
        otherwise
            smoothed_data = smoothdata(lctf, opts.smoothingMode, opts.smoothingWindow);
    end

    % For breath detection (no extra smoothing) the original code calls
    % findpeaks directly on flip_movmean_breath2, and uses that variable for
    % both detection and measurement.  We replicate that by using
    % smoothed_data == lctf in that case.
    detect_signal = smoothed_data;
    raw_for_extract = lctf;
    if strcmpi(opts.smoothingMode, 'none')
        % breath14.m uses flip_movmean_breath2 for everything (incl. extract)
        raw_for_extract = lctf;
    end

    figure;
    plot(time(start_idx:stop_idx), detect_signal(start_idx:stop_idx), 'k');
    xlabel('Time (s)'); ylabel('Amplitude');
    title(sprintf('%s', opts.figureSignalName));
    hold on;

    v_prom = opts.valleyProminence;

    [pks_b,           peak_loc]   = findpeaks(detect_signal(start_idx:stop_idx), ...
                                              'MinPeakProminence', b_prom, ...
                                              'MinPeakHeight',     b_height);
    [~,               valley_loc] = findpeaks(-detect_signal(start_idx:stop_idx), ...
                                              'MinPeakProminence', v_prom, ...
                                              'MinPeakHeight',     -b_height);

    valley_loc = valley_loc + start_idx - 1;
    peak_loc   = peak_loc   + start_idx - 1;

    % Reject peaks above reject_height and drop any peaks that fall in the
    % same valley-bounded window as a rejected peak.
    valid_peaks_idx     = pks_b <= reject_height;
    valid_peak_loc      = peak_loc(valid_peaks_idx);
    rejected_peak_loc   = peak_loc(~valid_peaks_idx);

    for i = 1:length(rejected_peak_loc)
        lvidx = find(valley_loc < rejected_peak_loc(i), 1, 'last');
        rvidx = find(valley_loc > rejected_peak_loc(i), 1, 'first');
        if ~isempty(lvidx) && ~isempty(rvidx)
            peaks_in_range = valid_peak_loc >= valley_loc(lvidx) & valid_peak_loc <= valley_loc(rvidx);
            valid_peak_loc(peaks_in_range) = [];
        end
    end
    peak_loc = valid_peak_loc;

    tvalley_loc = valley_loc(valley_loc >= start_idx & valley_loc <= stop_idx);

    plot(time(valid_peak_loc), detect_signal(valid_peak_loc), 'bx');
    plot(time(tvalley_loc),    detect_signal(tvalley_loc),    'ro');

    colors = lines(length(valid_peak_loc));
    for i = 1:length(valid_peak_loc)
        lvid = find(valley_loc < valid_peak_loc(i), 1, 'last');
        rvid = find(valley_loc > valid_peak_loc(i), 1, 'first');
        if ~isempty(lvid) && ~isempty(rvid)
            if valley_loc(lvid) >= start_idx && valley_loc(rvid) <= stop_idx
                start_idx_seg = valley_loc(lvid);
                end_idx_seg   = valley_loc(rvid);
                segment_time  = time(start_idx_seg:end_idx_seg);
                segment_data  = detect_signal(start_idx_seg:end_idx_seg);
                plot(segment_time, segment_data, 'Color', colors(i, :));
            end
        end
    end
    if strcmpi(opts.smoothingMode, 'none')
        legend(opts.figureSignalName, 'Valid Peaks', 'Detected Valleys');
    else
        legend(opts.figureSignalName, 'Detected Peaks', 'Detected Valleys');
    end
    hold off;

    f = gcf;
    if strcmpi(opts.fileFormat, 'tiff')
        exportgraphics(f, fullfile(outDir, 'PeaksAndValleys.tiff'));
    else
        exportgraphics(f, fullfile(outDir, 'DetectedWaveforms.pdf'), 'ContentType', 'vector');
    end

    %% --- SECTION 7: Peak-Centred Waveform Extraction ---------------------
    extracted_data = {};
    for i = 1:length(valley_loc) - 1
        s_idx = valley_loc(i);
        e_idx = valley_loc(i+1);

        peak_in_range_idx = find(peak_loc > s_idx & peak_loc < e_idx);
        if ~isempty(peak_in_range_idx)
            % Pick highest peak in this valley-to-valley range (by raw signal
            % amplitude, mirroring originals)
            [~, max_peak_idx] = max(raw_for_extract(peak_loc(peak_in_range_idx)));
            chosen_peak_idx   = peak_in_range_idx(max_peak_idx); %#ok<NASGU>

            data_range = raw_for_extract(s_idx:e_idx);
            data_range_resampled = interp1( ...
                linspace(0, (time(e_idx) - time(s_idx)) * 1000, length(data_range)), ...
                data_range, ...
                linspace(0, (time(e_idx) - time(s_idx)) * 1000, length(data_range)));
            extracted_data{end+1} = data_range_resampled(:)'; %#ok<AGROW>
        end
    end

    figure;
    hold on;
    for i = 1:length(extracted_data)
        tv = linspace(0, (length(extracted_data{i}) - 1) * (1000 / sampling_rate), ...
                      length(extracted_data{i}));
        plot(tv, extracted_data{i});
    end
    xlabel('Time (ms)'); ylabel('Amplitude');
    title('Data Ranges Based on Nearest Valleys to Peak');

    f = gcf;
    if strcmpi(opts.fileFormat, 'tiff')
        exportgraphics(f, fullfile(outDir, 'Extracted Peaks.tiff'));
    else
        exportgraphics(f, fullfile(outDir, 'Extracted Peaks.pdf'), 'ContentType', 'vector');
    end

    %% --- SECTION 8: Peak Alignment ---------------------------------------
    num_waveforms       = length(extracted_data);
    if num_waveforms == 0
        warning('No waveforms were extracted for "%s".  Skipping the rest of detection.', opts.signalLabel);
        return;
    end
    max_waveform_length = max(cellfun(@length, extracted_data));

    peak_indices = zeros(1, num_waveforms);
    for i = 1:num_waveforms
        [~, mi] = max(extracted_data{i});
        peak_indices(i) = mi;
    end

    max_peak_idx_align = max(peak_indices);
    shift_amounts      = max_peak_idx_align - peak_indices;

    aligned_waveforms = cell(num_waveforms, 1);
    for i = 1:num_waveforms
        wlen = length(extracted_data{i});
        aligned_waveform = NaN(1, max_waveform_length + max(shift_amounts));
        s_idx2 = shift_amounts(i) + 1;
        e_idx2 = s_idx2 + wlen - 1;
        aligned_waveform(s_idx2:e_idx2) = extracted_data{i};
        aligned_waveforms{i} = aligned_waveform;
    end

    aligned_time_vector = linspace(0, ...
        (max_waveform_length + max(shift_amounts) - 1) * time_per_sample, ...
         max_waveform_length + max(shift_amounts));

    figure;
    hold on;
    colors = lines(num_waveforms);
    for i = 1:num_waveforms
        plot(aligned_time_vector, aligned_waveforms{i}, 'Color', colors(i, :));
    end
    xlabel('Aligned Time (ms)'); ylabel('Amplitude');
    title('Waveforms Aligned by Peak');

    f = gcf;
    if strcmpi(opts.fileFormat, 'tiff')
        exportgraphics(f, fullfile(outDir, 'AlignedPeaks.tiff'));
    else
        exportgraphics(f, fullfile(outDir, 'PeakAligned.pdf'), 'ContentType', 'vector');
    end

    %% --- SECTION 8b: Custom Window (GCAMP / EMG only) --------------------
    if opts.useCustomWindow
        % Step 1 (Section 7c): build longest-waveform-length overlay for
        % reference; this runs once before the user dialog.
        longest_waveform_length = max(cellfun(@length, extracted_data));
        half_length = floor(longest_waveform_length / 2);
        num_peaks   = length(peak_loc);
        overlayed_windows = NaN(num_peaks, longest_waveform_length); %#ok<NASGU>

        for i = 1:num_peaks
            peak_idx_i = peak_loc(i);
            s_idx2 = max(peak_idx_i - half_length, 1);
            e_idx2 = min(peak_idx_i + half_length, length(lctf));
            window_data = lctf(s_idx2:e_idx2);

            if length(window_data) < longest_waveform_length
                padding = NaN(longest_waveform_length - length(window_data), 1);
                if s_idx2 == 1
                    window_data = [padding; window_data];
                else
                    window_data = [window_data; padding];
                end
            elseif length(window_data) > longest_waveform_length
                window_data = window_data(1:longest_waveform_length);
            end
            overlayed_windows(i, :) = window_data(:)';
        end

        % Step 2 (Section 7d): choose or reuse the custom window length.
        % On first run: interactive prompt with user satisfaction loop.
        % On re-runs:   reuse saved window_length_ms, skip all prompts.
        shortest_waveform_length_samples = min(cellfun(@length, extracted_data));
        longest_waveform_length_samples  = max(cellfun(@length, extracted_data));
        shortest_waveform_length_ms = shortest_waveform_length_samples * time_per_sample;
        longest_waveform_length_ms  = longest_waveform_length_samples  * time_per_sample;

        if isRerun && isfield(opts.presetParams, 'window_length_ms')
            % --- Reuse saved value (clamp to valid range for this window) ---
            window_length_ms = opts.presetParams.window_length_ms;
            window_length_ms = max(shortest_waveform_length_ms, ...
                               min(longest_waveform_length_ms, window_length_ms));
            fprintf('  [Reusing custom window]  %.2f ms\n', window_length_ms);

            window_length_samples = round(window_length_ms / time_per_sample);
            half_length_cw        = floor(window_length_samples / 2);
            overlayed_windows     = NaN(num_peaks, window_length_samples);

            for i = 1:num_peaks
                peak_idx_i = peak_loc(i);
                s_idx2 = max(peak_idx_i - half_length_cw, 1);
                e_idx2 = s_idx2 + window_length_samples - 1;
                if e_idx2 > length(lctf)
                    e_idx2 = length(lctf);
                    s_idx2 = e_idx2 - window_length_samples + 1;
                end
                window_data = lctf(s_idx2:e_idx2);
                if length(window_data) < window_length_samples
                    padding = NaN(window_length_samples - length(window_data), 1);
                    window_data = [window_data; padding];
                end
                overlayed_windows(i, :) = window_data(:)';
            end

            cw_time_vector = (0:window_length_samples - 1) * time_per_sample;
            figure;
            hold on;
            cw_colors = lines(num_peaks);
            for i = 1:num_peaks
                plot(cw_time_vector, overlayed_windows(i, :), ...
                     'Color', cw_colors(i, :), 'DisplayName', sprintf('Peak %d', i));
            end
            xlabel('Time (ms)'); ylabel('Amplitude');
            title(sprintf('Custom Window (%.2f ms — reused)', window_length_ms));
            hold off;

        else
            % --- First run: interactive prompt with satisfaction loop ---
            fprintf('The shortest waveform length is %.2f ms.\n', shortest_waveform_length_ms);
            fprintf('The longest  waveform length is %.2f ms.\n', longest_waveform_length_ms);

            valid_input = false;
            while ~valid_input
                window_length_ms = input(sprintf( ...
                    'Enter the window length in ms (between %.2f and %.2f): ', ...
                    shortest_waveform_length_ms, longest_waveform_length_ms));

                window_length_samples = round(window_length_ms / time_per_sample);
                if window_length_samples < shortest_waveform_length_samples || ...
                   window_length_samples > longest_waveform_length_samples
                    error('Invalid window length. Choose a value between the shortest and longest waveform lengths.');
                end

                half_length_cw    = floor(window_length_samples / 2);
                overlayed_windows = NaN(num_peaks, window_length_samples);

                for i = 1:num_peaks
                    peak_idx_i = peak_loc(i);
                    s_idx2 = max(peak_idx_i - half_length_cw, 1);
                    e_idx2 = s_idx2 + window_length_samples - 1;
                    if e_idx2 > length(lctf)
                        e_idx2 = length(lctf);
                        s_idx2 = e_idx2 - window_length_samples + 1;
                    end
                    window_data = lctf(s_idx2:e_idx2);
                    if length(window_data) < window_length_samples
                        padding = NaN(window_length_samples - length(window_data), 1);
                        window_data = [window_data; padding];
                    end
                    overlayed_windows(i, :) = window_data(:)';
                end

                cw_time_vector = (0:window_length_samples - 1) * time_per_sample;
                figure;
                hold on;
                cw_colors = lines(num_peaks);
                for i = 1:num_peaks
                    plot(cw_time_vector, overlayed_windows(i, :), ...
                         'Color', cw_colors(i, :), 'DisplayName', sprintf('Peak %d', i));
                end
                xlabel('Time (ms)'); ylabel('Amplitude');
                title('Custom Window');
                hold off;

                user_response = input('Are you satisfied with this window size? (yes/no): ', 's');
                if strcmpi(user_response, 'yes')
                    valid_input = true;
                else
                    close(gcf);
                end
            end
        end

        % Persist window_length_ms into capturedParams for reuse next window.
        capturedParams.window_length_ms = window_length_ms;

        f = gcf;
        exportgraphics(f, fullfile(outDir, 'CustomWindow.pdf'), 'ContentType', 'vector');
    end

    %% --- SECTION 9: Mean / SD of Extracted Data --------------------------
    max_length = max(cellfun(@length, extracted_data));
    mean_extracted_data = NaN(1, max_length);
    sd_extracted_data   = NaN(1, max_length);

    for col = 1:max_length
        data_col = cellfun(@(x) x(col), ...
            extracted_data(cellfun(@(x) length(x) >= col, extracted_data)), ...
            'UniformOutput', false);
        data_col = cell2mat(data_col);
        mean_extracted_data(col) = nanmean(data_col); %#ok<NANMEAN>
        sd_extracted_data(col)   = nanstd(data_col);  %#ok<NANSTD>
    end

    me_time_vector = (0:max_length - 1) * time_per_sample;

    figure;
    plot(me_time_vector, mean_extracted_data, 'b', 'DisplayName', 'Mean');
    hold on;
    plot(me_time_vector, sd_extracted_data,   'r', 'DisplayName', 'Standard Deviation');
    xlabel('Time (ms)'); ylabel('Amplitude');
    title(sprintf('Mean and Standard Deviation of Extracted Data, n=%d', length(extracted_data)));
    legend show;

    f = gcf;
    if strcmpi(opts.fileFormat, 'tiff')
        exportgraphics(f, fullfile(outDir, 'Mean&SDExtracted.tiff'));
    else
        exportgraphics(f, fullfile(outDir, 'Mean&SDExracted.pdf'), 'ContentType', 'vector');
    end

    %% --- SECTION 9b: Mean / SD of Aligned Data ---------------------------
    max_aligned_length = max(cellfun(@length, aligned_waveforms));
    mean_aligned_data  = NaN(1, max_aligned_length);
    sd_aligned_data    = NaN(1, max_aligned_length);

    for col = 1:max_aligned_length
        data_col = cellfun(@(x) x(col), aligned_waveforms, 'UniformOutput', false);
        data_col = cell2mat(data_col(~cellfun(@isempty, data_col)));
        mean_aligned_data(col) = nanmean(data_col); %#ok<NANMEAN>
        sd_aligned_data(col)   = nanstd(data_col);  %#ok<NANSTD>
    end

    ma_time_vector = (0:max_aligned_length - 1) * time_per_sample;

    figure;
    plot(ma_time_vector, mean_aligned_data, 'b', 'DisplayName', 'Mean');
    hold on;
    plot(ma_time_vector, sd_aligned_data,   'r', 'DisplayName', 'Standard Deviation');
    xlabel('Time (ms)'); ylabel('Amplitude');
    title(sprintf('Mean and Standard Deviation of Aligned Data, n=%d', num_waveforms));
    legend show;

    f = gcf;
    if strcmpi(opts.fileFormat, 'tiff')
        exportgraphics(f, fullfile(outDir, 'Mean&SDAligned.tiff'));
    else
        exportgraphics(f, fullfile(outDir, 'Mean&SDAligned.pdf'), 'ContentType', 'vector');
    end

    %% --- SECTION 10: CSV exports (BreathData.csv & WaveformData.csv) -----
    breath_data_table   = table;
    previous_peak_time  = NaN;
    uids                = [];
    min_ref_emg         = [];   % one minimum value per accepted cycle
    min_ref_emg_time    = [];   % time (s) at which that minimum occurs
                                % both populated only when opts.refSignal is set

    % Use raw_for_extract (matches breath14.m's flip_movmean_breath2 and the
    % GCAMP/EMG scripts' lctf) for amplitude/inhalation measurements.
    measure_signal = raw_for_extract;

    for i = 1:length(valley_loc) - 1
        s_idx = valley_loc(i);
        e_idx = valley_loc(i+1);

        peak_in_range_idx = find(peak_loc > s_idx & peak_loc < e_idx);
        if ~isempty(peak_in_range_idx)
            [~, max_peak_idx] = max(measure_signal(peak_loc(peak_in_range_idx)));
            chosen_peak_idx   = peak_in_range_idx(max_peak_idx);

            uid = time(peak_loc(chosen_peak_idx));
            uids = [uids; uid]; %#ok<AGROW>

            start_time_row = time(s_idx);
            height         = measure_signal(peak_loc(chosen_peak_idx));
            heightr        = measure_signal(peak_loc(chosen_peak_idx)) - measure_signal(s_idx);

            inhalation_time = time(peak_loc(chosen_peak_idx)) - time(s_idx);
            exhalation_time = time(e_idx) - time(peak_loc(chosen_peak_idx));
            breath_time     = inhalation_time + exhalation_time;

            inhalation_data = measure_signal(s_idx:peak_loc(chosen_peak_idx));
            half_amplitude  = height / 2;
            [~, half_amplitude_idx] = min(abs(inhalation_data - half_amplitude));
            half_amplitude_time = time(s_idx + half_amplitude_idx - 1);

            if isnan(previous_peak_time)
                peak_to_peak_period = 0;
            else
                peak_to_peak_period = time(peak_loc(chosen_peak_idx)) - previous_peak_time;
            end
            previous_peak_time = time(peak_loc(chosen_peak_idx));

            % Inhalation slope between 10% and 90% of the inhalation segment
            num_points = length(inhalation_data);
            ten_idx    = max(1, round(0.1 * num_points));
            ninety_idx = min(num_points, round(0.9 * num_points));
            x_data     = time(s_idx:peak_loc(chosen_peak_idx));
            x_10_90    = x_data(ten_idx:ninety_idx);
            y_10_90    = inhalation_data(ten_idx:ninety_idx);

            if length(x_10_90) > 1
                p = polyfit(x_10_90, y_10_90, 1);
                inhalation_slope = p(1);
            else
                inhalation_slope = NaN;
            end

            breath_data_table = [breath_data_table; ...
                table(uid, start_time_row, heightr, inhalation_time, ...
                      exhalation_time, breath_time, half_amplitude_time, ...
                      peak_to_peak_period, inhalation_slope)]; %#ok<AGROW>

            % Cross-reference with the optional external reference signal
            % (for breath detection: the processed EMG envelope EMG_TF).
            % The valley-to-valley index window [s_idx, e_idx] is the same
            % window that defines this cycle everywhere else in the loop, so
            % the min is taken over the exact same samples.
            if isfield(opts, 'refSignal') && ~isempty(opts.refSignal)
                % Record both the minimum value and the time it occurs
                % so the figure can mark it on the continuous signal.
                [min_val, min_offset]  = min(opts.refSignal(s_idx:e_idx));
                min_ref_emg      = [min_ref_emg;      min_val];                       %#ok<AGROW>
                min_ref_emg_time = [min_ref_emg_time; time(s_idx + min_offset - 1)];  %#ok<AGROW>
            end
        end     % end: if ~isempty(peak_in_range_idx)
    end         % end: for i = 1:length(valley_loc) - 1

    breath_data_table.Properties.VariableNames = { ...
        'UID', 'Start_Time_s', 'Amplitude', 'Inspiratory_Time_s', ...
        'Exhalation_Time_s', 'Breath_Time_s', 'Half_Amplitude_Time_s', ...
        'Peak_to_Peak_Period_s', 'Inspiratory_Slope'};

    % --- Breath-only: minimum processed-EMG value per respiratory cycle ----
    %
    % For each detected breath cycle the valley-to-valley window boundaries
    % (s_idx : e_idx, the same indices used for all other measurements) are
    % applied to opts.refSignal — the processed EMG envelope
    % dEMG = movmean(|EMG|×20, 20) — which shares the same Time_TF axis.
    % min(refSignal(s_idx:e_idx)) is therefore the nadir of the integrated
    % EMG activity during that specific respiratory cycle.
    %
    % This column only appears in Breath_Detection/BreathData.csv because
    % opts.refSignal is only set when runEventDetection is called for breath.
    if ~isempty(min_ref_emg)
        n_rows     = size(breath_data_table, 1);
        n_ref_vals = numel(min_ref_emg);
        if n_rows == n_ref_vals
            breath_data_table.Min_EMG_per_Cycle = min_ref_emg(:);
        else
            warning(['Skipping Min_EMG_per_Cycle column: feature row count ' ...
                     '(%d) does not match reference-signal value count (%d).'], ...
                     n_rows, n_ref_vals);
        end
    end
    % --- EMG-only: minimum of integrated-EMG waveform per detected event ---
    %
    % extracted_data{k} is the valley-to-valley waveform for event k taken
    % from the integrated EMG signal, so min(extracted_data{k}) is the lowest
    % point of the integrated EMG envelope within the event window — identical
    % to the column minimum in WaveformData.csv (ignoring NaN padding).
    % This block only runs during EMG detection (opts.computeMinIntegrated).
    if isfield(opts, 'computeMinIntegrated') && opts.computeMinIntegrated
        min_integrated_emg = cellfun(@min, extracted_data);   % one scalar per event

        % NOTE: the loop variable 'height' (peak amplitude) is still in scope
        % here and would shadow MATLAB's built-in height() table function.
        % Use size(...,1) to count table rows safely.
        n_rows      = size(breath_data_table, 1);
        n_waveforms = numel(min_integrated_emg);

        if n_rows == n_waveforms
            breath_data_table.Min_Integrated_EMG = min_integrated_emg(:);
        else
            warning(['Skipping Min_Integrated_EMG column: feature row count ' ...
                     '(%d) does not match waveform count (%d).'], ...
                     n_rows, n_waveforms);
        end
    end

    %% --- Figure: Min-EMG per cycle vs plethysmograph (time-locked) -------
    %%
    %% Only generated for breath detection (opts.refSignal set, min_ref_emg
    %% non-empty).  Subplot 1: continuous plethysmograph with detected peaks
    %% and valleys annotated.  Subplot 2: per-cycle minimum integrated-EMG
    %% plotted as a stem at each cycle UID (peak) time.  Both subplots share
    %% a locked x-axis so panning or zooming one moves the other in sync.
    if ~isempty(min_ref_emg)
        %% uid_times: numeric peak-time vector; uids is still numeric here
        %% (the cellstr conversion for WaveformData happens further below).
        uid_times = uids;

        fig_emg_plethy = figure("Name", "Min EMG per cycle vs Plethysmograph");

        ax_top = subplot(2, 1, 1);
        plot(time, lctf, "k", "LineWidth", 0.8);
        hold on;
        if ~isempty(peak_loc)
            plot(time(peak_loc), lctf(peak_loc), "bx", ...
                 "MarkerSize", 7, "LineWidth", 1.5);
        end
        if ~isempty(tvalley_loc)
            plot(time(tvalley_loc), lctf(tvalley_loc), "ro", ...
                 "MarkerSize", 5, "LineWidth", 1.2);
        end
        ylabel("Plethysmograph (a.u.)");
        title("Plethysmograph with detected cycles");
        legend("Plethy", "Peaks", "Valleys", "Location", "best");
        grid on;
        hold off;

        ax_bot = subplot(2, 1, 2);
        % Continuous processed EMG envelope over the detection window
        plot(time(start_idx:stop_idx), opts.refSignal(start_idx:stop_idx), ...
             "Color", [0.4 0.4 0.4], "LineWidth", 0.8);
        hold on;
        % Per-cycle minimum marked at its true time and amplitude
        scatter(min_ref_emg_time, min_ref_emg, 40, ...
                "filled", "MarkerFaceColor", [0.18 0.55 0.80], ...
                "MarkerEdgeColor", "w", "LineWidth", 0.8);
        ylabel("Integrated EMG (a.u.)");
        xlabel("Time (s)");
        title("Processed EMG with per-cycle minimum marked");
        legend("EMG envelope", "Cycle minimum", "Location", "best");
        grid on;
        hold off;

        %% Lock x-axes and zoom both panels to the detection window
        linkaxes([ax_top, ax_bot], "x");
        xlim(ax_top, [time(start_idx), time(stop_idx)]);

        if strcmpi(opts.fileFormat, "tiff")
            exportgraphics(fig_emg_plethy, ...
                fullfile(outDir, "MinEMG_vs_Plethysmograph.tiff"), ...
                "Resolution", 150);
        else
            exportgraphics(fig_emg_plethy, ...
                fullfile(outDir, "MinEMG_vs_Plethysmograph.pdf"), ...
                "ContentType", "vector");
        end
    end

    writetable(breath_data_table, fullfile(outDir, 'BreathData.csv'));

    % --- WaveformData.csv ---
    max_length_w  = max(cellfun(@length, extracted_data));
    wf_time_vec   = (0:max_length_w-1) / sampling_rate;

    padded_waveforms   = cellfun(@(x) [x, NaN(1, max_length_w - length(x))], ...
                                 extracted_data, 'UniformOutput', false);
    padded_waveforms   = cell2mat(padded_waveforms(:));
    transposed_waveforms = padded_waveforms';

    if isstring(uids)
        uids = cellstr(uids);
    elseif isnumeric(uids)
        uids = cellstr(string(uids));
    end

    waveform_table = array2table(transposed_waveforms, 'VariableNames', uids);
    waveform_table = addvars(waveform_table, wf_time_vec', 'Before', 1, ...
                             'NewVariableNames', 'UIDS');

    writetable(waveform_table, fullfile(outDir, 'WaveformData.csv'));

    fprintf('%s detection complete.  Outputs saved to "%s".\n', ...
            opts.signalLabel, outDir);
end