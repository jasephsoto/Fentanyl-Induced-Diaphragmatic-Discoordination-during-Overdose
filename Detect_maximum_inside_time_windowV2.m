%% Setup0.2
% Specify the ABF file path
clearvars
close all 
clc


fileName = ['/Users/jasephsoto/Desktop/MATLAB/abfload/ALS Colab/26520000/26520000.abf'];  % Change to your ABF file path
folderPath = '/Users/jasephsoto/Desktop/MATLAB/abfload/ALS Colab/26520000' % Change to your ABF file path


%% Import Breath Subsection Timestamps (CSV)

csvFile = fullfile(folderPath,'BreathSubsections_E1_I1_E2V2.csv');

if ~isfile(csvFile)
    error('CSV file not found: %s', csvFile);
end

breathTable = readtable(csvFile);

% Extract timestamps for each subsection
E1_start_s = breathTable.E1_start_s;
E1_stop_s  = breathTable.E1_stop_s;

I1_start_s = breathTable.I1_start_s;
I1_stop_s  = breathTable.I1_stop_s;

E2_start_s = breathTable.E2_start_s;
E2_stop_s  = breathTable.E2_stop_s;

numCycles = height(breathTable);

fprintf('Loaded %d breathing cycles from CSV file.\n', numCycles);

%% Load the ABF file
[signalData, si, header] = abf2load(fileName);

% Display header information (optional)
disp('Header information:');
disp(header);

% Verify that the ABF file contains multiple channels
[numSamples, numChannels] = size(signalData);

if numChannels < 3
    error('This ABF file does not contain 3 signals (channels). It contains %d channels.', numChannels);
end

time = (0:numSamples-1)' / si;   % time in seconds

%% Load Signals

% Plethysmography
plethys = signalData(:,1);

% EMG 1
emg = signalData(:,2);

% EMG 2
emg2 = signalData(:,3);

%% Signal Plotting

figure

% Plot Plethys
subplot(3,1,1)
plot(time, plethys, 'b-')
xlabel('Time (seconds)')
ylabel('Amplitude')
title('Raw Plethys')

% Plot EMG
subplot(3,1,2)
plot(time, emg, 'b-')
xlabel('Time (seconds)')
ylabel('Amplitude')
title('Raw EMG')

% Plot EMG2
subplot(3,1,3)
plot(time, emg2, 'b-')
xlabel('Time (seconds)')
ylabel('Amplitude')
title('Raw EMG2')

%% SECTION 12: EMG Processing

% --- User-defined smoothing window ---
prompt = 'Enter EMG moving mean window (samples, default = 20): ';
emg_smooth_window = input(prompt);

% Set default if empty or invalid
if isempty(emg_smooth_window) || emg_smooth_window < 1
    emg_smooth_window = 20;  % Default value
end

% --- Rectify EMG ---
emg_rect = abs(emg);
emg_rect2 = abs(emg2);

% --- Smooth EMG ---
emg_smooth = movmean(emg_rect, emg_smooth_window);
emg_smooth2 = movmean(emg_rect2, emg_smooth_window);

%% SECTION 14: EMG Noise Detection and Cleaning

% -------- USER PARAMETERS --------
emg_thresh        = input('Enter EMG1 noise detection threshold: ');
emg_thresh2        = input('Enter EMG2 noise detection threshold: ');

% Pre-event removal window (seconds)
pre_event_time    = input('Enter pre-event removal window (seconds, default = 0.02): ');
if isempty(pre_event_time)
    pre_event_time = 0.02;  % Default 20 ms
end

% Post-event removal window (seconds)
post_event_time   = input('Enter post-event removal window (seconds, default = 0.02): ');
if isempty(post_event_time)
    post_event_time = 0.02;  % Default 20 ms
end

fs = si;   % sampling rate (Hz)

pre_samp      = round(pre_event_time  * fs);
post_samp     = round(post_event_time * fs);

% -------- RECTIFY EMG --------
emg_rect = abs(emg);
emg_rect2 = abs(emg2);

% -------- PLOT RECTIFIED EMG --------
figure;

subplot(2,1,1)
plot(time, emg_rect, 'b');
yline(emg_thresh, 'r--', 'Threshold');
xlabel('Time (s)');
ylabel('Amplitude');
title('Rectified EMG with Detection Threshold');

subplot(2,1,2)
plot(time, emg_rect2, 'b');
yline(emg_thresh, 'r--', 'Threshold');
xlabel('Time (s)');
ylabel('Amplitude');
title('Rectified EMG with Detection Threshold');


linkaxes(findall(gcf,'Type','axes'),'x');

%% SECTION 15: Detect Noise Events

% Binary detection
noise_mask = emg_rect > emg_thresh;
noise_mask2 = emg_rect2 > emg_thresh2;

% Find contiguous noise regions
noise_diff = diff([0; noise_mask; 0]);
noise_diff2 = diff([0; noise_mask2; 0]);

event_starts = find(noise_diff == 1);
event_starts2 = find(noise_diff2 == 1);

event_ends   = find(noise_diff == -1) - 1;
event_ends2   = find(noise_diff2 == -1) - 1;

fprintf('Detected %d noise events.\n', length(event_starts));
fprintf('2Detected %d noise events.\n', length(event_starts2));


%% SECTION 16: Remove Noise Events and Fill Gaps Using Preceding Window (Filtered EMG)

emg_removed  = emg_smooth;    % EMG with NaNs for removed segments
emg_removed2  = emg_smooth2;    % EMG with NaNs for removed segments
emg_replaced = emg_smooth;    % EMG where gaps are filled
emg_replaced2 = emg_smooth2;    % EMG where gaps are filled

emg_replaced = movmean(emg_replaced, 30);    % EMG where gaps are filled
emg_replaced2 = movmean(emg_replaced2, 30);    % EMG where gaps are filled


% Get user-defined parameters
pre_post_time = input('Enter time before/after noise event to use for replacement (seconds, default = 0.01): ');
if isempty(pre_post_time)
    pre_post_time = 0.01;  % default 10 ms
end

fs = si;  % sampling rate in Hz
window_samples = round(pre_post_time * fs);

for i = 1:length(event_starts)

    % Define removal window
    rem_start = max(event_starts(i) - pre_samp, 1);
    rem_end   = min(event_ends(i)   + post_samp, length(emg_smooth));

    % -------- Remove (NaN) --------
    emg_removed(rem_start:rem_end) = NaN;

    % -------- Replacement using reference window logic --------
    repEndIdx   = rem_start - 1;
    repStartIdx = max(1, repEndIdx - (rem_end - rem_start));

    if repStartIdx < 1 || repEndIdx < 1 || (repEndIdx - repStartIdx) ~= (rem_end - rem_start)
        % If not enough samples, skip replacement
        continue;
    end

    % Extract replacement segment
    replacementSegment = emg_smooth(repStartIdx:repEndIdx);

    % Replace removed segment
    emg_replaced(rem_start:rem_end) = replacementSegment;
end

for ii = 1:length(event_starts2)

    % Define removal window
    rem_start2 = max(event_starts2(ii) - pre_samp, 1);
    rem_end2   = min(event_ends2(ii)   + post_samp, length(emg_smooth2));

    % -------- Remove (NaN) --------
    emg_removed2(rem_start2:rem_end2) = NaN;


    % -------- Replacement using reference window logic --------
    repEndIdx2   = rem_start2 - 1;
    repStartIdx2 = max(1, repEndIdx2 - (rem_end2 - rem_start2));
    
    if repStartIdx2 < 1 || repEndIdx2 < 1 || (repEndIdx2 - repStartIdx2) ~= (rem_end2 - rem_start2)
        % If not enough samples, skip replacement
        continue;
    end

    % Extract replacement segment
    replacementSegment2 = emg_smooth2(repStartIdx2:repEndIdx2);

    % Replace removed segment
    emg_replaced2(rem_start2:rem_end2) = replacementSegment2;
end

%% SECTION 17: Locate Signal Maxima Within Each Breath Cycle

% Preallocate outputs
plethys_peak_time = NaN(numCycles,1);
plethys_peak_val  = NaN(numCycles,1);

emg1_peak_time = NaN(numCycles,1);
emg1_peak_val  = NaN(numCycles,1);

emg2_peak_time = NaN(numCycles,1);
emg2_peak_val  = NaN(numCycles,1);

for i = 1:numCycles

    % Determine full cycle window using subsection timestamps
    cycle_start = min([E1_start_s(i), I1_start_s(i), E2_start_s(i)]);
    cycle_stop  = max([E1_stop_s(i),  I1_stop_s(i),  E2_stop_s(i)]);

    % Find indices inside cycle window
    idx = find(time >= cycle_start & time <= cycle_stop);

    if isempty(idx)
        continue
    end

    % Extract signal segments
    seg_plethys = plethys(idx);
    seg_emg1    = emg_replaced(idx);
    seg_emg2    = emg_replaced2(idx);

    % Detect maxima
    [plethys_peak_val(i), locP] = max(seg_plethys);
    [emg1_peak_val(i), loc1]    = max(seg_emg1);
    [emg2_peak_val(i), loc2]    = max(seg_emg2);

    % Convert to absolute time
    plethys_peak_time(i) = time(idx(locP));
    emg1_peak_time(i)    = time(idx(loc1));
    emg2_peak_time(i)    = time(idx(loc2));

end

%% Create Output Table

Peak_Table = table( ...
    plethys_peak_time, ...
    plethys_peak_val, ...
    emg1_peak_time, ...
    emg1_peak_val, ...
    emg2_peak_time, ...
    emg2_peak_val, ...
    'VariableNames',{ ...
    'Plethys_Peak_Time_s', ...
    'Plethys_Peak_Value', ...
    'EMG1_Peak_Time_s', ...
    'EMG1_Peak_Value', ...
    'EMG2_Peak_Time_s', ...
    'EMG2_Peak_Value'});

%% Export CSV

outputFile = fullfile(folderPath,'Signal_PeakTimes_PerCycle.csv');
writetable(Peak_Table,outputFile);

fprintf('Exported signal peak times and values to:\n%s\n',outputFile);

%% SECTION 18: Plot Detected Cycle Maxima

figure

% Plethys Plot
subplot(3,1,1)
plot(time, plethys, 'b')
hold on
scatter(plethys_peak_time, plethys_peak_val, 40, 'r', 'filled')
xlabel('Time (s)')
ylabel('Amplitude')
title('Plethys with Detected Cycle Maxima')
legend('Plethys','Detected Maxima')

% EMG1 Plot
subplot(3,1,2)
plot(time, emg_replaced, 'b')
hold on
scatter(emg1_peak_time, emg1_peak_val, 40, 'r', 'filled')
xlabel('Time (s)')
ylabel('Amplitude')
title('EMG1 Smoothed Signal with Detected Cycle Maxima')
legend('EMG1 Smooth','Detected Maxima')

% EMG2 Plot
subplot(3,1,3)
plot(time, emg_replaced2, 'b')
hold on
scatter(emg2_peak_time, emg2_peak_val, 40, 'r', 'filled')
xlabel('Time (s)')
ylabel('Amplitude')
title('EMG2 Smoothed Signal with Detected Cycle Maxima')
legend('EMG2 Smooth','Detected Maxima')

% Link axes for synchronized zoom
linkaxes(findall(gcf,'Type','axes'),'x');