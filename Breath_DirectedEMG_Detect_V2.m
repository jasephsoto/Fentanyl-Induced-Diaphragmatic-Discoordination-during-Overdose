%% Setup0.2
% Specify the ABF file path
clearvars
close all 
clc

fileName = ['/Users/jasephsoto/Desktop/MATLAB/abfload/Discordination Data Summary/Raw ABF Files/25o25002.abf'];  % Change to your ABF file path
folderPath = '/Users/jasephsoto/Desktop/MATLAB/abfload/Discordination Data Summary/Raw ABF Files' % Change to your ABF file path

% Load the ABF file
[signalData, si, header] = abf2load(fileName);

% Display header information (optional)
disp('Header information:');
disp(header);

% Verify that the ABF file contains multiple channels
[numSamples, numChannels] = size(signalData);
if numChannels < 2
    error('This ABF file does not contain 2 signals (channels). It contains %d channels.', numChannels);
end

time = (0:numSamples-1)' / si;   % time in seconds


% Load Plethy signal
plethys = signalData(:,1);

% Load EMG signal
emg = signalData(:,2);

%% Signal plotting
% Plot signal from channel 1
subplot(2, 1, 1);
plot(time, plethys, 'b-');  
xlabel('Time (seconds)');
ylabel('Amplitude');
title('Raw Plethys');
hold on;  

% Plot signal from channel 2
subplot(2, 1, 2);
plot(time, signalData(:, 2), 'b-');  % Signal from channel 2
xlabel('Time (seconds)');
ylabel('Amplitude');
title('Raw EMG');
%% Peak and Valley Detection
% Prompt user to enter values or use defaults
user_b_prom = input('Enter value for breath prominence (or press Enter to use default of 0.5): ', 's');
if isempty(user_b_prom)
    b_prom = peak_prom;
else
    b_prom = str2double(user_b_prom);
end

user_b_height = input('Enter value for breath height (or press Enter to use default of 1): ', 's');
if isempty(user_b_height)
    b_height = peak_height;
else
    b_height = str2double(user_b_height);
end

reject_height = input('Enter maximum height for rejecting peaks (or press Enter to skip): ', 's');
if isempty(reject_height)
    reject_height = Inf;
else
    reject_height = str2double(reject_height);
end
%% SECTION 5: Window for Peak Detection

% Print available time window
min_time = min(time);
max_time = max(time);
fprintf('The time range is from %.2f to %.2f seconds.\n', min_time, max_time);

% User prompt for detection window
start_time = input('Enter the start time for peak detection (in seconds): ');
stop_time = input('Enter the stop time for peak detection (in seconds): ');

% Validate input time
if start_time < min_time || stop_time > max_time || start_time >= stop_time
    error('Invalid start or stop time. Please ensure start time is less than stop time and within the time range.');
end
clc;
start_idx = find(time >= start_time, 1);
stop_idx = find(time <= stop_time, 1, 'last');

stored_start_idx = start_idx;
stored_stop_idx = stop_idx;

%% Peak and Valley Detection
%Rectify & Smooth
smoothed_data = movmean(plethys, 1); % change smoothing here
filt_smooth = movmean(plethys, 1);

v_prom = input('Enter the valley prom: ');  % Valley prominence
v_height = input('Enter the valley height: ');  % Valley height threshold

figure;
plot(time(start_idx:stop_idx), smoothed_data(start_idx:stop_idx), 'r');
xlabel('Time (s)');
ylabel('Amplitude');
title('Smoothed breath Signal');
hold on;

[pks_b, peak_loc] = findpeaks(smoothed_data(start_idx:stop_idx), 'MinPeakProminence', b_prom, 'MinPeakHeight', b_height);
[inverted_pks_b, valley_loc] = findpeaks(-smoothed_data(start_idx:stop_idx), 'MinPeakProminence', v_prom, 'MinPeakHeight', -b_height);
valley_loc = valley_loc + start_idx - 1;
peak_loc = peak_loc + start_idx - 1;

valid_peaks_idx = pks_b <= reject_height;
valid_peak_loc = peak_loc(valid_peaks_idx);
rejected_peak_loc = peak_loc(~valid_peaks_idx);


for i = 1:length(rejected_peak_loc)
    lvidx = find(valley_loc < rejected_peak_loc(i), 1, 'last');
    rvidx = find(valley_loc > rejected_peak_loc(i), 1, 'first');
    
    if ~isempty(lvidx) && ~isempty(rvidx)
        peaks_in_range = valid_peak_loc >= valley_loc(lvidx) & valid_peak_loc <= valley_loc(rvidx);
        valid_peak_loc(peaks_in_range) = [];
    end
end
peak_loc = valid_peak_loc;

tvalley_loc = valley_loc(valley_loc >= start_idx& valley_loc <= stop_idx);

plot(time(valid_peak_loc), smoothed_data(valid_peak_loc), 'bx');
plot(time(tvalley_loc), smoothed_data(tvalley_loc), 'ro');
colors = lines(length(valid_peak_loc));

for i = 1:length(valid_peak_loc)
    lvid = find(valley_loc < valid_peak_loc(i), 1, 'last');
    rvid = find(valley_loc > valid_peak_loc(i), 1, 'first');
    
    if ~isempty(lvid) && ~isempty(rvid)
        if valley_loc(lvid) >= start_idx && valley_loc(rvid) <= stop_idx
            start_idx_seg = valley_loc(lvid);
            end_idx_seg = valley_loc(rvid);
            segment_time = time(start_idx_seg:end_idx_seg);
            segment_data = smoothed_data(start_idx_seg:end_idx_seg);
            plot(segment_time, segment_data, 'Color', colors(i, :));
        end
    end
end
legend('Breath Signal', 'Detected Peaks', 'Detected Valleys');
hold off;

% Save the figure
f = gcf;
exportFileName = fullfile(folderPath, 'DetectedWaveforms.pdf');
exportgraphics(f, exportFileName, 'ContentType', 'vector');

%% SECTION 5.1: Peak Extracted

extracted_data = {};

for i = 1:length(valley_loc) - 1  % Iterate through valleys
    start_idx = valley_loc(i);
    end_idx = valley_loc(i+1);
    
    % Find peaks within the current valley-to-valley range
    peak_in_range_idx = find(peak_loc > start_idx & peak_loc < end_idx);
    
    if ~isempty(peak_in_range_idx)
        % Find the highest peak within the range
        [~, max_peak_idx] = max(filt_smooth(peak_loc(peak_in_range_idx)));
        chosen_peak_idx = peak_in_range_idx(max_peak_idx);
        
        % Extract data between the valleys
        data_range = filt_smooth(start_idx:end_idx);
        data_range_resampled = interp1(linspace(0, (time(end_idx) - time(start_idx)) * 1000, length(data_range)), data_range, linspace(0, (time(end_idx) - time(start_idx)) * 1000, length(data_range)));
        extracted_data{end+1} = data_range_resampled(:)';
    end
end

% Plot extracted data
figure;
hold on;
for i = 1:length(extracted_data)
    time_vector = linspace(0, (length(extracted_data{i}) - 1) * (1), length(extracted_data{i}));
    plot(time_vector, extracted_data{i});
end
xlabel('Time (ms)');
ylabel('Amplitude');
title('Data Ranges Based on Nearest Valleys to Peak');

% Save the figure
f = gcf;
exportFileName = fullfile(folderPath, 'Extracted Peaks.pdf');
exportgraphics(f, exportFileName, 'ContentType', 'vector');

%% SECTION 5.2: Peak Alignment


num_waveforms = length(extracted_data);

max_waveform_length = max(cellfun(@length, extracted_data));

peak_indices = zeros(1, num_waveforms);
for i = 1:num_waveforms
    [~, max_idx] = max(extracted_data{i});
    peak_indices(i) = max_idx;
end

max_peak_idx = max(peak_indices);
shift_amounts = max_peak_idx - peak_indices;

aligned_waveforms = cell(num_waveforms, 1);
for i = 1:num_waveforms
    waveform_length = length(extracted_data{i});
    aligned_waveform = NaN(1, max_waveform_length + max(shift_amounts));
    start_idx = shift_amounts(i) + 1;
    end_idx = start_idx + waveform_length - 1;
    aligned_waveform(start_idx:end_idx) = extracted_data{i};
    aligned_waveforms{i} = aligned_waveform;
end

max_time_length = (max_waveform_length + max(shift_amounts) - 1) * 0.001;
time_vector = linspace(0, max_time_length, max_waveform_length + max(shift_amounts));

% Plotting
figure;
hold on;
colors = lines(num_waveforms);
for i = 1:num_waveforms
    plot(time_vector, aligned_waveforms{i}, 'Color', colors(i, :));
end

xlabel('Time (s)');
ylabel('Amplitude');
title('Waveforms Aligned by Peak');

f = gcf;
exportFileName = fullfile(folderPath, 'PeakAligned.pdf');
exportgraphics(f, exportFileName, 'ContentType', 'vector');

%% SECTION 5.3

longest_waveform_length = max(cellfun(@length, extracted_data));
half_length = floor(longest_waveform_length / 2);
num_peaks = length(peak_loc);
overlayed_windows = NaN(num_peaks, longest_waveform_length);

for i = 1:num_peaks
    peak_idx = peak_loc(i);
    
    start_idx = max(peak_idx - half_length, 1); 
    end_idx   = min(peak_idx + half_length, length(filt_smooth)); 
    
    % Extract and force to row vector
    window_data = filt_smooth(start_idx:end_idx);
    window_data = window_data(:)';   % <--- FIX
    
    % Pad or trim to match desired length
    if length(window_data) < longest_waveform_length
        padding = NaN(1, longest_waveform_length - length(window_data));
        if start_idx == 1
            window_data = [padding, window_data];  % Pad left
        else
            window_data = [window_data, padding];  % Pad right
        end
    elseif length(window_data) > longest_waveform_length
        window_data = window_data(1:longest_waveform_length);
    end
    
    overlayed_windows(i, :) = window_data;
end

%% SECTION 5.4

valid_input = false;

while ~valid_input
    shortest_waveform_length_samples = min(cellfun(@length, extracted_data));
    longest_waveform_length_samples = max(cellfun(@length, extracted_data));

    shortest_waveform_length_ms = shortest_waveform_length_samples * 0.001;
    longest_waveform_length_ms = longest_waveform_length_samples * 0.001;

    fprintf('The shortest waveform length is %.2f ms.\n', shortest_waveform_length_ms);
    fprintf('The longest waveform length is %.2f ms.\n', longest_waveform_length_ms);
    window_length_ms = input(sprintf('Enter the window length in ms (between %.2f and %.2f): ', shortest_waveform_length_ms, longest_waveform_length_ms));

    window_length_samples = round(window_length_ms / 0.001);
    if window_length_samples < shortest_waveform_length_samples || window_length_samples > longest_waveform_length_samples
        error('Invalid window length. Please choose a value between the shortest and longest waveform lengths.');
    end

    half_length = floor(window_length_samples / 2);
    overlayed_windows = NaN(num_peaks, window_length_samples);

    for i = 1:num_peaks
        peak_idx = peak_loc(i);
        start_idx = max(peak_idx - half_length, 1);
        end_idx = start_idx + window_length_samples - 1;

        if end_idx > length(filt_smooth)
            end_idx = length(filt_smooth);
            start_idx = end_idx - window_length_samples + 1;
        end

        window_data = filt_smooth(start_idx:end_idx);
        if length(window_data) < window_length_samples
            padding = NaN(1, window_length_samples - length(window_data));
            window_data = [window_data, padding];  
        end

        overlayed_windows(i, :) = window_data;
    end

    time_vector = (0:window_length_samples - 1) * 0.001;

    % Plotting
    figure;
    hold on;
    colors = lines(num_peaks);
    for i = 1:num_peaks
        plot(time_vector, overlayed_windows(i, :), 'Color', colors(i, :), 'DisplayName', sprintf('Peak %d', i));
    end

    xlabel('Time (ms)');
    ylabel('Amplitude');
    title('Custom Window');
    hold off;

    user_response = input('Are you satisfied with this window size? (yes/no): ', 's');
    if strcmpi(user_response, 'yes')
        valid_input = true;
    else
        close(gcf);
    end
end

f = gcf;
exportFileName = fullfile(folderPath, 'CustomWindow.pdf');
exportgraphics(f, exportFileName, 'ContentType', 'vector');

%% SECTION 5.5: Mean and SD of Extracted Data

window_size_ms = 100;
window_size_samples = round(window_size_ms * 0.001 / 1000);

max_length = max(cellfun(@length, extracted_data));

mean_extracted_data = NaN(1, max_length);
sd_extracted_data = NaN(1, max_length);

for col = 1:max_length
    data_col = cellfun(@(x) x(col), extracted_data(cellfun(@(x) length(x) >= col, extracted_data)), 'UniformOutput', false);
    data_col = cell2mat(data_col);
    mean_extracted_data(col) = nanmean(data_col);
    sd_extracted_data(col) = nanstd(data_col);
end

time_vector = (0:max_length - 1) * 0.001;

% Plotting
figure;
plot(time_vector, mean_extracted_data, 'b', 'DisplayName', 'Mean');
hold on;
plot(time_vector, sd_extracted_data, 'r', 'DisplayName', 'Standard Deviation');
xlabel('Time (ms)');
ylabel('Amplitude');
title(sprintf('Mean and Standard Deviation of Extracted Data, n=%d', length(extracted_data)));
legend show;

f = gcf;
exportFileName = fullfile(folderPath, 'Mean&SDExracted.pdf');
exportgraphics(f, exportFileName, 'ContentType', 'vector');

0%% SECTION 5.6: Mean and SD of Aligned Data

max_aligned_length = max(cellfun(@length, aligned_waveforms));
mean_aligned_data = NaN(1, max_aligned_length);
sd_aligned_data = NaN(1, max_aligned_length);

for col = 1:max_aligned_length
    data_col = cellfun(@(x) x(col), aligned_waveforms, 'UniformOutput', false);
    data_col = cell2mat(data_col(~cellfun(@isempty, data_col)));
    mean_aligned_data(col) = nanmean(data_col);
    sd_aligned_data(col) = nanstd(data_col);
end

time_vector = (0:max_aligned_length - 1) * 0.001;

% Plotting
figure('Visible', 'on');
plot(time_vector, mean_aligned_data, 'b', 'DisplayName', 'Mean');
hold on;
plot(time_vector, sd_aligned_data, 'r', 'DisplayName', 'Standard Deviation');
xlabel('Time (ms)');
ylabel('Amplitude');
title(sprintf('Mean and Standard Deviation of Aligned Data, n=%d', num_waveforms));
legend show;

assignin('base', 'mean_aligned_data', mean_aligned_data);
assignin('base', 'sd_aligned_data', sd_aligned_data);


f = gcf;
exportFileName = fullfile(folderPath, 'Mean&SDAligned.pdf');
exportgraphics(f, exportFileName, 'ContentType', 'vector');

%% SECTION 5.7: Exports (Updated for Valley-to-Valley Detection)

breath_data_table = table;
previous_peak_time = NaN;
uids = [];

% Loop over valleys instead of peaks
for i = 1:length(valley_loc) - 1  % Iterate through valleys
    start_idx = valley_loc(i);
    end_idx = valley_loc(i+1);
    
    % Find peaks within the current valley-to-valley range
    peak_in_range_idx = find(peak_loc > start_idx & peak_loc < end_idx);
    
    if ~isempty(peak_in_range_idx)
        % Find the highest peak within the range
        [~, max_peak_idx] = max(filt_smooth(peak_loc(peak_in_range_idx)));
        chosen_peak_idx = peak_in_range_idx(max_peak_idx);
        
        uid = time(peak_loc(chosen_peak_idx));  
        uids = [uids; uid];
        
        start_time = time(start_idx);
        height = filt_smooth(peak_loc(chosen_peak_idx));
        heightr = filt_smooth(peak_loc(chosen_peak_idx)) - filt_smooth(start_idx);
        
        inhalation_time = time(peak_loc(chosen_peak_idx)) - time(start_idx); 
        exhalation_time = time(end_idx) - time(peak_loc(chosen_peak_idx));  
        breath_time = inhalation_time + exhalation_time;  
        
        % Half amplitude time
        inhalation_data = filt_smooth(start_idx:peak_loc(chosen_peak_idx));
        half_amplitude = height / 2;
        [~, half_amplitude_idx] = min(abs(inhalation_data - half_amplitude));
        half_amplitude_time = time(start_idx + half_amplitude_idx - 1);

        if isnan(previous_peak_time)
            peak_to_peak_period = 0;
        else
            peak_to_peak_period = time(peak_loc(chosen_peak_idx)) - previous_peak_time;
        end
        previous_peak_time = time(peak_loc(chosen_peak_idx));
        
        % Compute the inhalation slope (between 10% and 90% points)
        num_points = length(inhalation_data);
        ten_percent_idx = max(1, round(0.1 * num_points));  
        ninety_percent_idx = min(num_points, round(0.9 * num_points));
        
        x_data = time(start_idx:peak_loc(chosen_peak_idx));
        x_10_90 = x_data(ten_percent_idx:ninety_percent_idx);
        y_10_90 = inhalation_data(ten_percent_idx:ninety_percent_idx);

        if length(x_10_90) > 1
            p = polyfit(x_10_90, y_10_90, 1);
            inhalation_slope = p(1);
        else
            inhalation_slope = NaN;
        end
        
        % Store data in table
        breath_data_table = [breath_data_table; table(uid, start_time, heightr, inhalation_time, exhalation_time, breath_time, half_amplitude_time, peak_to_peak_period, inhalation_slope)];
    end
end

% Export the updated table
breath_data_table.Properties.VariableNames = {'UID', 'Start_Time_s', 'Amplitude', 'Inspiratory_Time_s', 'Exhalation_Time_s', 'Breath_Time_s', 'Half_Amplitude_Time_s', 'Peak_to_Peak_Period_s', 'Inspiratory_Slope'};
csvFileName = fullfile(folderPath, 'Breath.csv');
writetable(breath_data_table, csvFileName);

max_length = max(cellfun(@length, extracted_data));
time_vector = (0:max_length-1) / si;

padded_waveforms = cellfun(@(x) [x, NaN(1, max_length - length(x))], extracted_data, 'UniformOutput', false);
padded_waveforms = cell2mat(padded_waveforms(:));
transposed_waveforms = padded_waveforms';
if isstring(uids)
    uids = cellstr(uids);
elseif isnumeric(uids)
    uids = cellstr(string(uids));
end

waveform_table = array2table(transposed_waveforms, 'VariableNames', uids);
waveform_table = addvars(waveform_table, time_vector', 'Before', 1, 'NewVariableNames', 'UIDS');

csvFileNameWaveforms = fullfile(folderPath, 'WaveformDataBreath.csv');
writetable(waveform_table, csvFileNameWaveforms);


fprintf('Breath done\n');

%% SECTION 6: Export Event Start–Stop Times (CSV)

event_start_time = [];
event_stop_time  = [];
event_peak_time  = [];

for i = 1:length(valid_peak_loc)
    lvid = find(valley_loc < valid_peak_loc(i), 1, 'last');
    rvid = find(valley_loc > valid_peak_loc(i), 1, 'first');

    if ~isempty(lvid) && ~isempty(rvid)
        if valley_loc(lvid) >= start_idx && valley_loc(rvid) <= stop_idx
            event_start_time(end+1,1) = time(valley_loc(lvid));
            event_peak_time(end+1,1)  = time(valid_peak_loc(i));
            event_stop_time(end+1,1)  = time(valley_loc(rvid));
        end
    end
end

% Assemble matrix
EventMatrix = [ ...
    event_start_time, ...
    event_peak_time, ...
    event_stop_time, ...
    event_stop_time - event_start_time ];

% Convert to table for labeled CSV export
EventTable = table( ...
    event_start_time, ...
    event_peak_time, ...
    event_stop_time, ...
    event_stop_time - event_start_time, ...
    'VariableNames', {'StartTime_s','PeakTime_s','StopTime_s','Duration_s'});

% Write CSV
csvFileName = fullfile(folderPath, 'DetectedEvents_StartStop.csv');
writetable(EventTable, csvFileName);

disp(['Event CSV saved to: ', csvFileName]);

%% SECTION 7: Subdivide Events into E1 / I1 / E2 (Height-Gated I1)

I1_min_height = input('Enter minimum I1 height (positive value): ');

E1_start = [];
E1_stop  = [];
I1_start = [];
I1_stop  = [];
E2_start = [];
E2_stop  = [];

for i = 1:length(valid_peak_loc)

    % Find bounding valleys
    lvid = find(valley_loc < valid_peak_loc(i), 1, 'last');
    rvid = find(valley_loc > valid_peak_loc(i), 1, 'first');

    if isempty(lvid) || isempty(rvid)
        continue
    end

    v_start = valley_loc(lvid);
    v_stop  = valley_loc(rvid);

    seg_idx  = v_start:v_stop;
    seg_sig  = smoothed_data(seg_idx);
    seg_time = time(seg_idx);

    % ---------- E1: valley → first zero crossing ----------
    zc_up = find(seg_sig(1:end-1) < 0 & seg_sig(2:end) >= 0, 1, 'first');
    if isempty(zc_up)
        continue
    end

    E1_start(end+1,1) = seg_time(1);
    E1_stop(end+1,1)  = seg_time(zc_up);

    % ---------- I1: gated by minimum height ----------
    I1_start(end+1,1) = seg_time(zc_up);

    reached_height = false;
    I1_end_idx = [];

    for k = zc_up+1:length(seg_sig)

        % Has minimum height been reached?
        if ~reached_height && seg_sig(k) >= I1_min_height
            reached_height = true;
        end

        % End I1 only AFTER height reached AND signal goes negative
        if reached_height && seg_sig(k) < 0
            I1_end_idx = k;
            break
        end
    end

    if isempty(I1_end_idx)
        % If never completed, assign end at valley
        I1_end_idx = length(seg_sig);
    end

    I1_stop(end+1,1) = seg_time(I1_end_idx);

    % ---------- E2: end of I1 → next valley ----------
    E2_start(end+1,1) = seg_time(I1_end_idx);
    E2_stop(end+1,1)  = seg_time(end);
end

%% SECTION 8: Plot E1 / I1 / E2 Subsections

figure;
plot(time(start_idx:stop_idx), smoothed_data(start_idx:stop_idx), ...
     'Color', [0.7 0.7 0.7], 'LineWidth', 1);
hold on;

for i = 1:length(E1_start)

    % E1 – Blue
    idx = time >= E1_start(i) & time <= E1_stop(i);
    plot(time(idx), smoothed_data(idx), 'b', 'LineWidth', 2);

    % I1 – Red
    idx = time >= I1_start(i) & time <= I1_stop(i);
    plot(time(idx), smoothed_data(idx), 'r', 'LineWidth', 2);

    % E2 – Green
    idx = time >= E2_start(i) & time <= E2_stop(i);
    plot(time(idx), smoothed_data(idx), 'g', 'LineWidth', 2);
end

xlabel('Time (s)');
ylabel('Amplitude');
title('Breath Subsections: E1 / I1 / E2');
legend({'Signal','E1','I1','E2'}, 'Location', 'best');
hold off;

%% SECTION 9: Export Subsection Timing Matrix (E1 / I1 / E2)

SubsectionTable = table( ...
    E1_start, E1_stop, ...
    I1_start, I1_stop, ...
    E2_start, E2_stop, ...
    'VariableNames', { ...
        'E1_start_s','E1_stop_s', ...
        'I1_start_s','I1_stop_s', ...
        'E2_start_s','E2_stop_s'});

csvFileName = fullfile(folderPath, 'BreathSubsections_E1_I1_E2.csv');
writetable(SubsectionTable, csvFileName);

disp(['Subsection timing CSV saved to: ', csvFileName]);

%% SECTION 10: Average Subsection Waveforms (Time-Normalized)

nNorm = 200;   % number of points for normalization

E1_mat = [];
I1_mat = [];
E2_mat = [];

for i = 1:length(E1_start)

    % ----- E1 -----
    idx = time >= E1_start(i) & time <= E1_stop(i);
    sig = smoothed_data(idx);
    if numel(sig) > 5
        E1_mat(end+1,:) = interp1( ...
            linspace(0,1,numel(sig)), sig, linspace(0,1,nNorm));
    end

    % ----- I1 -----
    idx = time >= I1_start(i) & time <= I1_stop(i);
    sig = smoothed_data(idx);
    if numel(sig) > 5
        I1_mat(end+1,:) = interp1( ...
            linspace(0,1,numel(sig)), sig, linspace(0,1,nNorm));
    end

    % ----- E2 -----
    idx = time >= E2_start(i) & time <= E2_stop(i);
    sig = smoothed_data(idx);
    if numel(sig) > 5
        E2_mat(end+1,:) = interp1( ...
            linspace(0,1,numel(sig)), sig, linspace(0,1,nNorm));
    end
end

% Compute means
E1_mean = mean(E1_mat, 1, 'omitnan');
I1_mean = mean(I1_mat, 1, 'omitnan');
E2_mean = mean(E2_mat, 1, 'omitnan');

t_norm = linspace(0, 100, nNorm);  % percent of phase

%% SECTION 11: Plot Average E1 / I1 / E2 Waveforms

figure;
hold on;

plot(t_norm, E1_mean, 'b', 'LineWidth', 3);
plot(t_norm, I1_mean, 'r', 'LineWidth', 3);
plot(t_norm, E2_mean, 'g', 'LineWidth', 3);

xlabel('Normalized Phase Time (%)');
ylabel('Amplitude');
title('Average Breath Phase Waveforms');
legend({'E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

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

% --- Smooth EMG ---
emg_smooth = movmean(emg_rect, emg_smooth_window);

%% SECTION 13: Plot Raw and Processed EMG

figure;

subplot(2,1,1)
plot(time, emg, 'b');
xlabel('Time (s)');
ylabel('Amplitude');
title('Raw EMG');

subplot(2,1,2)
plot(time, emg_smooth, 'r');
xlabel('Time (s)');
ylabel('Amplitude');
title('Rectified + Smoothed EMG');

linkaxes(findall(gcf,'Type','axes'),'x');

%% SECTION 14: EMG Noise Detection and Cleaning

% -------- USER PARAMETERS --------
emg_thresh        = input('Enter EMG noise detection threshold: ');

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

% -------- PLOT RECTIFIED EMG --------
figure;
plot(time, emg_rect, 'b');
yline(emg_thresh, 'r--', 'Threshold');
xlabel('Time (s)');
ylabel('Amplitude');
title('Rectified EMG with Detection Threshold');

%% SECTION 15: Detect Noise Events

% Binary detection
noise_mask = emg_rect > emg_thresh;

% Find contiguous noise regions
noise_diff = diff([0; noise_mask; 0]);
event_starts = find(noise_diff == 1);
event_ends   = find(noise_diff == -1) - 1;

fprintf('Detected %d noise events.\n', length(event_starts));


%% SECTION 16: Remove Noise Events and Fill Gaps Using Preceding Window (Filtered EMG)

emg_removed  = emg_smooth;    % EMG with NaNs for removed segments
emg_replaced = emg_smooth;    % EMG where gaps are filled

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


%% SECTION 17: Plot EMG Cleaning Results

figure;

subplot(3,1,1)
plot(time, emg, 'g');
title('Original EMG');
ylabel('Amplitude');

subplot(3,1,2)
plot(time, emg_removed, 'b');
title('EMG with Noise Events Removed (NaN)');
ylabel('Amplitude');

subplot(3,1,3)
plot(time, emg_replaced, 'r');
title('EMG with Noise Events Replaced (Baseline)');
xlabel('Time (s)');
ylabel('Amplitude');

linkaxes(findall(gcf,'Type','axes'),'x');

%% SECTION 18: Plot Plethys with Phases and Replaced EMG

figure;

% --------------------- Top subplot: Plethys with phases ---------------------
subplot(2,1,1);
plot(time(start_idx:stop_idx), plethys(start_idx:stop_idx), 'k', 'LineWidth', 1);
hold on;

for i = 1:length(E1_start)
    % E1 phase (blue)
    idx = time >= E1_start(i) & time <= E1_stop(i);
    plot(time(idx), plethys(idx), 'b', 'LineWidth', 2);

    % I1 phase (red)
    idx = time >= I1_start(i) & time <= I1_stop(i);
    plot(time(idx), plethys(idx), 'r', 'LineWidth', 2);

    % E2 phase (green)
    idx = time >= E2_start(i) & time <= E2_stop(i);
    plot(time(idx), plethys(idx), 'g', 'LineWidth', 2);
end

xlabel('Time (s)');
ylabel('Plethysmography Amplitude');
title('Plethys with E1/I1/E2 Subsections');
legend({'Plethys','E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

% --------------------- Bottom subplot: Replaced EMG ---------------------
subplot(2,1,2);
plot(time(start_idx:stop_idx), emg_replaced(start_idx:stop_idx), 'm', 'LineWidth', 1);
xlabel('Time (s)');
ylabel('EMG Amplitude');
title('Replaced EMG Signal');
grid on;

% Link x-axes for zoom/pan alignment
linkaxes(findall(gcf,'Type','axes'),'x');

%% SECTION 20: Subsegment Replaced EMG by Breath Phases

% Initialize cell arrays to store EMG segments
EMG_E1 = cell(length(E1_start),1);
EMG_I1 = cell(length(I1_start),1);
EMG_E2 = cell(length(E2_start),1);

for i = 1:length(E1_start)
    % E1 segment
    idx = time >= E1_start(i) & time <= E1_stop(i);
    EMG_E1{i} = emg_replaced(idx);

    % I1 segment
    idx = time >= I1_start(i) & time <= I1_stop(i);
    EMG_I1{i} = emg_replaced(idx);

    % E2 segment
    idx = time >= E2_start(i) & time <= E2_stop(i);
    EMG_E2{i} = emg_replaced(idx);
end

disp('EMG subsegments for E1, I1, and E2 extracted.');

%% SECTION 21: Plot Plethys and Replaced EMG with E1/I1/E2

figure;

% ---------------- Top subplot: Plethys with phases ----------------
subplot(2,1,1);
plot(time(start_idx:stop_idx), plethys(start_idx:stop_idx), 'k', 'LineWidth', 1);
hold on;

for i = 1:length(E1_start)
    % E1 phase
    idx = time >= E1_start(i) & time <= E1_stop(i);
    plot(time(idx), plethys(idx), 'b', 'LineWidth', 2);

    % I1 phase
    idx = time >= I1_start(i) & time <= I1_stop(i);
    plot(time(idx), plethys(idx), 'r', 'LineWidth', 2);

    % E2 phase
    idx = time >= E2_start(i) & time <= E2_stop(i);
    plot(time(idx), plethys(idx), 'g', 'LineWidth', 2);
end

xlabel('Time (s)');
ylabel('Plethys Amplitude');
title('Plethys Signal with E1/I1/E2 Subsections');
legend({'Plethys','E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

% ---------------- Bottom subplot: Replaced EMG with phases ----------------
subplot(2,1,2);
plot(time(start_idx:stop_idx), emg_replaced(start_idx:stop_idx), 'k', 'LineWidth', 1);
hold on;

for i = 1:length(E1_start)
    % E1 phase
    idx = time >= E1_start(i) & time <= E1_stop(i);
    plot(time(idx), emg_replaced(idx), 'b', 'LineWidth', 2);

    % I1 phase
    idx = time >= I1_start(i) & time <= I1_stop(i);
    plot(time(idx), emg_replaced(idx), 'r', 'LineWidth', 2);

    % E2 phase
    idx = time >= E2_start(i) & time <= E2_stop(i);
    plot(time(idx), emg_replaced(idx), 'g', 'LineWidth', 2);
end

xlabel('Time (s)');
ylabel('EMG Amplitude');
title('Replaced EMG with E1/I1/E2 Subsections');
legend({'EMG','E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;


% Link x-axes for synchronized zoom/pan
linkaxes(findall(gcf,'Type','axes'),'x');

%% SECTION 22: Compute Time-Normalized Integrated EMG for Each Subsection (FIXED)

EMG_E1_norm = NaN(length(EMG_E1),1);
EMG_I1_norm = NaN(length(EMG_I1),1);
EMG_E2_norm = NaN(length(EMG_E2),1);

for i = 1:length(EMG_E1)

    % ---------- E1 ----------
    idx = time >= E1_start(i) & time <= E1_stop(i);
    t = time(idx);
    y = EMG_E1{i};

    if numel(t) > 1 && numel(y) == numel(t)
        EMG_E1_norm(i) = trapz(t(:), y(:)) / (t(end) - t(1));
    end

    % ---------- I1 ----------
    idx = time >= I1_start(i) & time <= I1_stop(i);
    t = time(idx);
    y = EMG_I1{i};

    if numel(t) > 1 && numel(y) == numel(t)
        EMG_I1_norm(i) = trapz(t(:), y(:)) / (t(end) - t(1));
    end

    % ---------- E2 ----------
    idx = time >= E2_start(i) & time <= E2_stop(i);
    t = time(idx);
    y = EMG_E2{i};

    if numel(t) > 1 && numel(y) == numel(t)
        EMG_E2_norm(i) = trapz(t(:), y(:)) / (t(end) - t(1));
    end
end

% Create table for export
EMG_norm_table = table(...
    EMG_E1_norm, EMG_I1_norm, EMG_E2_norm, ...
    'VariableNames', {'E1_meanEMG','I1_meanEMG','E2_meanEMG'});

% Define CSV file path
csvFileName = fullfile(folderPath, 'EMG_TimeNormalizedPerPhase.csv');

% Export to CSV
writetable(EMG_norm_table, csvFileName);

disp(['Time-normalized EMG per phase exported to: ', csvFileName]);

%% SECTION 23: Export Summary Plots (Sections 11 and 21)

exportDir = folderPath;   % Use existing output folder

%% ---------- Export SECTION 11: Average E1 / I1 / E2 Waveforms ----------

fig11 = figure('Color','w','Position',[100 100 800 500]);
hold on;

plot(t_norm, E1_mean, 'b', 'LineWidth', 3);
plot(t_norm, I1_mean, 'r', 'LineWidth', 3);
plot(t_norm, E2_mean, 'g', 'LineWidth', 3);

xlabel('Normalized Phase Time (%)');
ylabel('Amplitude');
title('Average Breath Phase Waveforms');
legend({'E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

exportgraphics(fig11, ...
    fullfile(exportDir, 'AvgBreathPhases_E1_I1_E2.pdf'), ...
    'ContentType', 'vector');

close(fig11);


%% ---------- Export SECTION 21: Plethys + Replaced EMG with E1/I1/E2 ----------

exportDir = folderPath;   % Use existing output folder

fig11 = figure;
hold on;

plot(t_norm, E1_mean, 'b', 'LineWidth', 3);
plot(t_norm, I1_mean, 'r', 'LineWidth', 3);
plot(t_norm, E2_mean, 'g', 'LineWidth', 3);

xlabel('Normalized Phase Time (%)');
ylabel('Amplitude');
title('Average Breath Phase Waveforms');
legend({'E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

exportgraphics(fig11, ...
    fullfile(exportDir, 'AvgBreathPhases_E1_I1_E2.pdf'), ...
    'ContentType', 'vector');

close(fig11);



fig21 = figure;

subplot(2,1,1);
plot(time(start_idx:stop_idx), plethys(start_idx:stop_idx), ...
     'k', 'LineWidth', 1);
hold on;

for i = 1:length(E1_start)

    idx = time >= E1_start(i) & time <= E1_stop(i);
    plot(time(idx), plethys(idx), 'b', 'LineWidth', 2);

    idx = time >= I1_start(i) & time <= I1_stop(i);
    plot(time(idx), plethys(idx), 'r', 'LineWidth', 2);

    idx = time >= E2_start(i) & time <= E2_stop(i);
    plot(time(idx), plethys(idx), 'g', 'LineWidth', 2);
end

xlabel('Time (s)');
ylabel('Plethys Amplitude');
title('Plethys with E1 / I1 / E2 Subsections');
legend({'Plethys','E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

% ---------------- Bottom subplot: EMG ----------------
subplot(2,1,2);
plot(time(start_idx:stop_idx), emg_replaced(start_idx:stop_idx), ...
     'k', 'LineWidth', 1);
hold on;

for i = 1:length(E1_start)

    idx = time >= E1_start(i) & time <= E1_stop(i);
    plot(time(idx), emg_replaced(idx), 'b', 'LineWidth', 2);

    idx = time >= I1_start(i) & time <= I1_stop(i);
    plot(time(idx), emg_replaced(idx), 'r', 'LineWidth', 2);

    idx = time >= E2_start(i) & time <= E2_stop(i);
    plot(time(idx), emg_replaced(idx), 'g', 'LineWidth', 2);
end

xlabel('Time (s)');
ylabel('EMG Amplitude');
title('Replaced EMG with E1 / I1 / E2 Subsections');
legend({'EMG','E1','I1','E2'}, 'Location', 'best');
grid on;
hold off;

linkaxes(findall(fig21,'Type','axes'),'x');

exportgraphics(fig21, ...
    fullfile(exportDir, 'Plethys_EMG_E1_I1_E2.pdf'), ...
    'ContentType', 'vector');

close(fig21);

fprintf('Section 11 and Section 21 plots exported successfully.\n');