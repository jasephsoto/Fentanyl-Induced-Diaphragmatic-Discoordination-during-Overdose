%% Phase Coordination Analysis: Control vs Treated (C vs A ONLY)
clear
clc
close all

%% 1. Load CSV files

[controlFile,controlPath] = uigetfile('*.csv','Select CONTROL EventTimes.csv');
[treatedFile,treatedPath] = uigetfile('*.csv','Select TREATED experiment CSV');

controlData = readmatrix(fullfile(controlPath,controlFile));
treatedData = readmatrix(fullfile(treatedPath,treatedFile));

%% Extract columns

% A = reference event
% C = event type 2
% D = cycle start

A_control = controlData(:,2);
C_control = controlData(:,3);
D_control = controlData(:,4);

A_treated = treatedData(:,2);
C_treated = treatedData(:,3);
D_treated = treatedData(:,4);

%% Compute cycle lengths

cycleLen_control = diff(D_control);
cycleLen_control(end+1) = median(cycleLen_control);

cycleLen_treated = diff(D_treated);
cycleLen_treated(end+1) = median(cycleLen_treated);

%% 2. Compute phase differences (C vs A)

phase_C_control = 2*pi*((C_control - A_control)./cycleLen_control);
phase_C_treated = 2*pi*((C_treated - A_treated)./cycleLen_treated);

%% Wrap phases to [0 2π)

phase_C_control = mod(phase_C_control,2*pi);
phase_C_treated = mod(phase_C_treated,2*pi);

%% Remove NaNs

phase_C_control = phase_C_control(~isnan(phase_C_control));
phase_C_treated = phase_C_treated(~isnan(phase_C_treated));

%% ------------------------------------------------------------------------
%% Determine Ideal Block Size Using Circular Autocorrelation
%% ------------------------------------------------------------------------

maxLag = 200;

function blockSize = estimate_block_size_circular(phaseData,maxLag,label)

phaseData = phaseData(:);

x = cos(phaseData);
y = sin(phaseData);

x = x - mean(x);
y = y - mean(y);

[acf_x,lags] = xcorr(x,maxLag,'coeff');
[acf_y,~] = xcorr(y,maxLag,'coeff');

posIdx = lags >= 0;
acf_x = acf_x(posIdx);
acf_y = acf_y(posIdx);
lags  = lags(posIdx);

acf = (acf_x + acf_y)/2;

N = length(phaseData);
conf = 2/sqrt(N);

idx = find(abs(acf) < conf,1,'first');

if isempty(idx)
    idx = round(maxLag/2);
end

corrLength = lags(idx);

blockSize = round(1.5 * corrLength);
blockSize = max(blockSize,10);

figure
stem(lags,acf,'filled')
hold on
yline(conf,'r--')
yline(-conf,'r--')
xline(corrLength,'k','LineWidth',2)

xlabel('Lag (cycles)')
ylabel('Circular Autocorrelation')
title(label)
grid on

fprintf('\n%s\n',label)
fprintf('Circular correlation length: %d cycles\n',corrLength)
fprintf('Recommended block size: %d cycles\n',blockSize)

end

%% Estimate block sizes

block_C_control = estimate_block_size_circular(phase_C_control,maxLag,'Control C vs A');
block_C_treated = estimate_block_size_circular(phase_C_treated,maxLag,'Treated C vs A');

blockSize = round(mean([block_C_control block_C_treated]));

fprintf('\nFinal recommended block size: %d cycles\n',blockSize)

%% 3. Compute Phase Locking Values (PLV)

PLV_C_control = abs(mean(exp(1i*phase_C_control)));
PLV_C_treated = abs(mean(exp(1i*phase_C_treated)));

meanPhase_C_control = angle(mean(exp(1i*phase_C_control)));
meanPhase_C_treated = angle(mean(exp(1i*phase_C_treated)));

%% 4. Polar histograms

figure

subplot(1,2,1)
polarhistogram(phase_C_control,20,'Normalization','probability')
hold on
polarplot([meanPhase_C_control meanPhase_C_control],[0 PLV_C_control],'r','LineWidth',3)
title('Control: C vs A')

subplot(1,2,2)
polarhistogram(phase_C_treated,20,'Normalization','probability')
hold on
polarplot([meanPhase_C_treated meanPhase_C_treated],[0 PLV_C_treated],'r','LineWidth',3)
title('Treated: C vs A')

sgtitle('Phase Coordination Analysis')

%% 5. Kuiper Test

nperm = 2000;

[p_C, k_C] = kuiper_two_sample_block_test( ...
    phase_C_control, phase_C_treated, nperm, blockSize);

fprintf('\nTwo-Sample Kuiper Test Results\n')
fprintf('-----------------------------------\n')

fprintf('C vs A (Control vs Treated)\n')
fprintf('Kuiper statistic: %.4f\n',k_C)
fprintf('p-value: %.4f\n\n',p_C)

%% Save results

KuiperTable = table(p_C,k_C);
KuiperTable.Properties.VariableNames = ...
{'p_C_vs_A','KuiperStat_C'};

writetable(KuiperTable,'kuiper_test_results.csv');

%% ------------------------------------------------------------------------
%% Two-Sample Kuiper Test with Block Permutation
%% ------------------------------------------------------------------------

function [p,V] = kuiper_two_sample_block_test(a,b,nperm,blockSize)

a = mod(a,2*pi);
b = mod(b,2*pi);

a = sort(a);
b = sort(b);

na = length(a);
nb = length(b);

allvals = sort([a;b]);

Fa = arrayfun(@(x) sum(a<=x)/na,allvals);
Fb = arrayfun(@(x) sum(b<=x)/nb,allvals);

Dplus  = max(Fa - Fb);
Dminus = max(Fb - Fa);

V = Dplus + Dminus;

combined = [a; b];
labels   = [zeros(na,1); ones(nb,1)];

N = length(combined);
nBlocks = floor(N/blockSize);

count = 0;

for i = 1:nperm

idx = reshape(1:(nBlocks*blockSize),blockSize,nBlocks)';

permOrder = randperm(nBlocks);
idx_perm = idx(permOrder,:)';
idx_perm = idx_perm(:);

if nBlocks*blockSize < N
idx_perm = [idx_perm; (nBlocks*blockSize+1:N)'];
end

perm_labels = labels(idx_perm);

a_perm = combined(perm_labels==0);
b_perm = combined(perm_labels==1);

if isempty(a_perm) || isempty(b_perm)
continue
end

na_p = length(a_perm);
nb_p = length(b_perm);

allvals = sort([a_perm; b_perm]);

Fa = arrayfun(@(x) sum(a_perm<=x)/na_p,allvals);
Fb = arrayfun(@(x) sum(b_perm<=x)/nb_p,allvals);

Dplus  = max(Fa - Fb);
Dminus = max(Fb - Fa);

Vperm = Dplus + Dminus;

if Vperm >= V
count = count + 1;
end

end

p = (count+1)/(nperm+1);

end

%% Linear Histograms (C vs A)

nbins = 20;
edges = linspace(0,2*pi,nbins+1);

figure

subplot(1,2,1)
histogram(phase_C_control,edges,'Normalization','probability')
title('Control: C vs A')
xlabel('Phase (radians)')
ylabel('Probability')
xlim([0 2*pi])
ylim([0 0.25])
grid on

subplot(1,2,2)
histogram(phase_C_treated,edges,'Normalization','probability')
title('Treated: C vs A')
xlabel('Phase (radians)')
ylabel('Probability')
xlim([0 2*pi])
ylim([0 0.25])
grid on

sgtitle('Phase Distributions (Linear Histogram)')

%% Overlay Histogram Comparison

figure
hold on

histogram(phase_C_control,edges,'Normalization','probability')
histogram(phase_C_treated,edges,'Normalization','probability')

xlabel('Phase (radians)')
ylabel('Probability')
title('C vs A Phase Distribution Comparison')

legend('Control','Treated')

xlim([0 2*pi])
grid on

%% Export Mean Phase and PLV Results

PhasePLVTable = table( ...
    meanPhase_C_control, PLV_C_control, ...
    meanPhase_C_treated, PLV_C_treated);

PhasePLVTable.Properties.VariableNames = { ...
    'MeanPhase_C_Control','PLV_C_Control', ...
    'MeanPhase_C_Treated','PLV_C_Treated'};

writetable(PhasePLVTable,'phase_plv_results_C_vs_A.csv');

disp('Mean phase angles and PLV values exported.')

%% Export Figures as PDF

figHandles = findall(0,'Type','figure');

for i = 1:length(figHandles)

    fig = figHandles(i);

    % Make figure active
    figure(fig);

    % Create filename
    filename = sprintf('Figure_%d.pdf',fig.Number);

    % Export as vector PDF
    exportgraphics(fig,filename,'ContentType','vector');

end

disp('All figures exported as PDF.')