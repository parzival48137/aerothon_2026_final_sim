function Final_simulation_wind()
%% Hybrid-Electric UAV Mission Control Dashboard
%% (v4.3 – Mission Phase panel height fixed; all other panels unchanged)

%% ---------- Configuration ----------
CFG.fix_charge_fuel = true;
CFG.run_sweep       = true;
CFG.sweep_points    = 6;
CFG.sweep_dt        = 30;
CFG.ref_endurance_h = 10;
CFG.aux_power_kW    = 6.0;

%% ===== BATTERY CHEMISTRY =====
CHEM = struct( ...
    'name',    {'Li-ion NMC (flight-ready)', 'Semi-solid', 'Solid-state', 'Li-Sulfur (stretch)', 'Amprius Silicon-Anode'}, ...
    'specE',   {150, 320, 350, 400, 450}, ...
    'Ccont',   {3.0, 2.0, 2.5, 1.5, 2.0}, ...
    'Cpeak',   {5.0, 3.2, 4.0, 2.4, 3.5}, ...
    'maturity',{'Certified, flight-proven', ...
                '2026 automotive-first; aviation pathway TBD', ...
                'Early cells 2026; aviation ~2030+', ...
                'No FAA/EASA standard yet', ...
                'Amprius Si-anode – highest commercial pack energy density'});

MOTORCFG = struct( ...
    'name', {'Single motor (Max Endurance)', 'Twin motor (Mission-Safe)'}, ...
    'count', {1, 2}, ...
    'mass_kg', {25.0, 30.0}, ...
    'out_frac', {0, 0.55}, ...
    'note', {'Motor failure = total loss of thrust.', ...
             'Surviving motor can complete RTB if check passes.'});

%% ---------- Theme ----------
COL.bg        = [0.96 0.97 0.98];
COL.card      = [1.00 1.00 1.00];
COL.cardEdge  = [0.85 0.88 0.92];
COL.navy      = [0.07 0.16 0.32];
COL.navySoft  = [0.35 0.42 0.55];
COL.teal      = [0.05 0.55 0.55];
COL.amber     = [0.85 0.55 0.10];
COL.green     = [0.16 0.60 0.30];
COL.red       = [0.78 0.20 0.20];
COL.grayNode  = [0.80 0.82 0.86];
COL.fuelFlow  = [0.85 0.55 0.10];
COL.elecFlow  = [0.10 0.35 0.75];
COL.chgFlow   = [0.45 0.70 0.45];
COL.extSys    = [0.55 0.25 0.70];
COL.tile      = [0.975 0.98 0.99];
COL.tileEdge  = [0.88 0.90 0.94];

scr = get(groot,'ScreenSize');
W = min(1900, scr(3)-20);  H = min(1120, scr(4)-30);
fig = uifigure('Name','Hybrid-Electric UAV – Mission Control (Physics-Based + Live Cruise Speed)', ...
    'Position',[max(5,(scr(3)-W)/2) max(10,(scr(4)-H)/2) W H], 'Color',COL.bg);

mainGrid = uigridlayout(fig, [6 1]);
mainGrid.RowHeight = {100, 92, 88, 105, '1x', 72};
mainGrid.RowSpacing = 4;
mainGrid.Padding = [6 6 6 6];
mainGrid.BackgroundColor = COL.bg;

%% ================= HEADER =================
header = uigridlayout(mainGrid, [1 5]);
header.Layout.Row = 1;
header.ColumnWidth = {140, '1x', '1x', '1x', 340};
header.ColumnSpacing = 5;
header.BackgroundColor = COL.bg;

titleCard = card(header, COL);
titleCard.Layout.Column = 1;
tg = uigridlayout(titleCard, [2 1]);
tg.BackgroundColor = COL.card;
uilabel(tg, 'Text','MISSION', 'FontSize',11, 'FontColor',COL.navySoft);
uilabel(tg, 'Text','CONTROL', 'FontSize',17, 'FontWeight','bold', 'FontColor',COL.navy);

[engCard, engSlider, engValLbl] = designCard(header, COL, 'ENGINE SIZE', 'kW', [40 200], 70, [40 120 200]);
engCard.Layout.Column = 2;

[battCard, battSlider, battValLbl] = designCard(header, COL, 'BATTERY CAPACITY', 'kWh', [8 50], 22, [8 25 50]);
battCard.Layout.Column = 3;

[radCard, radSlider, radValLbl] = designCard(header, COL, 'OPERATIONAL RADIUS', 'km', [150 500], 200, [150 300 500]);
radCard.Layout.Column = 4;

statusCard = card(header, COL);
statusCard.Layout.Column = 5;
sg = uigridlayout(statusCard, [4 1]);
sg.RowHeight = {18, '1x', 16, 18};
sg.RowSpacing = 2;
sg.BackgroundColor = COL.card;
statusBigLabel = uilabel(sg, 'Text','', 'FontWeight','bold', 'FontSize',15, 'HorizontalAlignment','center');
summaryLabel = uilabel(sg, 'Text','', 'FontSize',8, 'FontColor',COL.navySoft, ...
    'HorizontalAlignment','center', 'WordWrap','on', 'VerticalAlignment','top');
findFeasibleBtn = uibutton(sg, 'Text','Find Smallest Feasible Propulsion', 'FontSize',8.5, ...
    'ButtonPushedFcn', @(~,~) findSmallestFeasible());
psoBtn = uibutton(sg, 'Text','Run PSO Fuzzy Optimizer', 'FontSize',8.5, ...
    'BackgroundColor',COL.teal, 'FontColor',[1 1 1], ...
    'ButtonPushedFcn', @(~,~) runPSOOptimizer());

%% ================= WIND + ALTITUDE + CRUISE SPEED =================
windRow = uigridlayout(mainGrid, [1 5]);
windRow.Layout.Row = 2;
windRow.ColumnWidth = {'1x', '1x', '0.9x', '0.9x', 170};
windRow.ColumnSpacing = 5;
windRow.BackgroundColor = COL.bg;

[headCard, headSlider, headValLbl] = designCard(windRow, COL, 'HEADWIND', 'km/h', [0 60], 0, [0 30 60]);
headCard.Layout.Column = 1;
[tailCard, tailSlider, tailValLbl] = designCard(windRow, COL, 'TAILWIND', 'km/h', [0 60], 0, [0 30 60]);
tailCard.Layout.Column = 2;
[altCard, altSlider, altValLbl] = designCard(windRow, COL, 'CRUISE ALTITUDE', 'm', [3000 10000], 5000, [3000 6500 10000]);
altCard.Layout.Column = 3;
[spdCard, spdSlider, spdValLbl] = designCard(windRow, COL, 'CRUISE SPEED', 'km/h', [200 400], 250, [200 300 400]);
spdCard.Layout.Column = 4;

windNoteCard = card(windRow, COL);
windNoteCard.Layout.Column = 5;
wng = uigridlayout(windNoteCard, [1 1]);
wng.BackgroundColor = COL.card;
uilabel(wng, 'Text', 'Cruise speed changes aero power, leg time and endurance in real time. Wind affects ground speed only.', ...
    'FontSize',7.5, 'FontColor',COL.navySoft, 'WordWrap','on');

%% ================= PAYLOAD + MTOW + EMS QUICK =================
payloadRow = uigridlayout(mainGrid, [1 3]);
payloadRow.Layout.Row = 3;
payloadRow.ColumnWidth = {'1x', '1x', '1.3x'};
payloadRow.ColumnSpacing = 5;
payloadRow.BackgroundColor = COL.bg;

[payloadCard, payloadSlider, payloadValLbl] = designCard(payloadRow, COL, 'PAYLOAD', 'kg', [200 500], 200, [200 350 500]);
payloadCard.Layout.Column = 1;

[mtowCard, mtowSlider, mtowValLbl] = designCard(payloadRow, COL, 'MTOW', 'kg', [1000 1500], 1000, [1000 1250 1500]);
mtowCard.Layout.Column = 2;

emsQuickCard = card(payloadRow, COL);
emsQuickCard.Layout.Column = 3;
eqg = uigridlayout(emsQuickCard, [2 1]);
eqg.RowHeight = {15, '1x'};
eqg.BackgroundColor = COL.card;
eqg.Padding = [6 3 6 3];
uilabel(eqg, 'Text','EMS STATUS', 'FontSize',8.5, 'FontWeight','bold', 'FontColor',COL.navySoft);
emsQuickLbl = uilabel(eqg, 'Text','Hybrid | Aux 6.0 kW | System Eff —', ...
    'FontSize',8.5, 'FontColor',COL.navy, 'WordWrap','on', 'VerticalAlignment','top');

%% ================= POWER CORE =================
powerCoreRow = uigridlayout(mainGrid, [1 3]);
powerCoreRow.Layout.Row = 4;
powerCoreRow.ColumnWidth = {'1x', '1x', '1.3x'};
powerCoreRow.ColumnSpacing = 5;
powerCoreRow.BackgroundColor = COL.bg;

[chemCard, chemDD, chemNoteLbl] = dropdownCard(powerCoreRow, COL, 'BATTERY CHEMISTRY', {CHEM.name}, CHEM(1).name, CHEM(1).maturity);
chemCard.Layout.Column = 1;

[motorCard, motorDD, motorNoteLbl] = dropdownCard(powerCoreRow, COL, 'MOTOR CONFIGURATION', {MOTORCFG.name}, MOTORCFG(1).name, MOTORCFG(1).note);
motorCard.Layout.Column = 2;

rtbCard = card(powerCoreRow, COL);
rtbCard.Layout.Column = 3;
rtbGrid = uigridlayout(rtbCard, [2 1]);
rtbGrid.RowHeight = {14, '1x'};
rtbGrid.Padding = [6 3 6 3];
rtbGrid.BackgroundColor = COL.card;
uilabel(rtbGrid, 'Text','MOTOR-OUT / RTB SAFETY', 'FontSize',8.5, 'FontWeight','bold', 'FontColor',COL.navySoft);
rtbLbl = uilabel(rtbGrid, 'Text','', 'FontSize',8, 'FontColor',COL.navySoft, 'WordWrap','on', 'VerticalAlignment','top');

%% ================= CONTENT =================
content = uigridlayout(mainGrid, [1 3]);
content.Layout.Row = 5;
content.ColumnWidth = {'1.15x', '1x', '1x'};
content.ColumnSpacing = 5;
content.BackgroundColor = COL.bg;

%% ---- LEFT ----
leftCol = uigridlayout(content, [2 1]);
leftCol.RowHeight = {'1.15x', '1x'};
leftCol.RowSpacing = 5;
leftCol.BackgroundColor = COL.bg;

flowCardOuter = card(leftCol, COL);
flowCardOuter.Layout.Row = 1;
flowGrid = uigridlayout(flowCardOuter, [2 1]);
flowGrid.RowHeight = {18, '1x'};
flowGrid.BackgroundColor = COL.card;
uilabel(flowGrid, 'Text','LIVE PROPULSION ENERGY FLOW (Parallel-Series + External Systems)', ...
    'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
flowAx = uiaxes(flowGrid);
flowAx.XLim = [0 115]; flowAx.YLim = [0 44];
flowAx.XTick = []; flowAx.YTick = [];
flowAx.Box = 'off'; flowAx.Color = COL.card;
flowAx.XColor = 'none'; flowAx.YColor = 'none';
hold(flowAx,'on');

mapAltOuter = card(leftCol, COL);
mapAltOuter.Layout.Row = 2;
mapAltGrid = uigridlayout(mapAltOuter, [2 1]);
mapAltGrid.RowHeight = {16, '1x'};
mapAltGrid.BackgroundColor = COL.card;
uilabel(mapAltGrid, 'Text','3D MISSION SCENE', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
sceneAx = uiaxes(mapAltGrid);
sceneAx.Color = COL.card; sceneAx.XColor = COL.navySoft; sceneAx.YColor = COL.navySoft; sceneAx.ZColor = COL.navySoft;
sceneAx.GridColor = COL.cardEdge; sceneAx.GridAlpha = 0.85; sceneAx.Box = 'off'; sceneAx.FontSize = 7.5;
view(sceneAx, -35, 22);
xlabel(sceneAx,'Range (km)','Color',COL.navySoft,'FontSize',7.5);
ylabel(sceneAx,'Cross-range (km)','Color',COL.navySoft,'FontSize',7.5);
zlabel(sceneAx,'Altitude (km)','Color',COL.navySoft,'FontSize',7.5);
grid(sceneAx,'on'); hold(sceneAx,'on');

%% ---- MIDDLE ----
% *** ONLY CHANGE: Mission Phase row height increased from 48 → 58 ***
midCol = uigridlayout(content, [3 1]);
midCol.RowHeight = {185, 58, '1x'};   % KPI / Phase / Power   ← fixed here
midCol.RowSpacing = 5;
midCol.BackgroundColor = COL.bg;

kpiOuter = card(midCol, COL);
kpiOuter.Layout.Row = 1;
kpiGrid = uigridlayout(kpiOuter, [2 1]);
kpiGrid.RowHeight = {16, '1x'};
kpiGrid.BackgroundColor = COL.card;
uilabel(kpiGrid, 'Text','LIVE TELEMETRY', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
tileGrid = uigridlayout(kpiGrid, [3 3]);
tileGrid.BackgroundColor = COL.card;
tileGrid.Padding = [0 0 0 0];
tileGrid.RowSpacing = 2; tileGrid.ColumnSpacing = 2;

[~, airspeedVal] = kpiTile(tileGrid, COL, 'AIRSPEED', 'km/h', COL.teal);
[~, altVal]      = kpiTile(tileGrid, COL, 'ALTITUDE', 'm', COL.teal);
[~, socVal]      = kpiTile(tileGrid, COL, 'BATTERY SoC', '%', COL.elecFlow);
[~, fuelVal]     = kpiTile(tileGrid, COL, 'FUEL REMAINING', 'kg', COL.amber);
[~, fuelRateVal] = kpiTile(tileGrid, COL, 'FUEL FLOW', 'kg/h', COL.amber);
[~, fuelUsedVal] = kpiTile(tileGrid, COL, 'FUEL USED', 'kg', COL.amber);
[~, engPVal]     = kpiTile(tileGrid, COL, 'ENGINE LOAD', '%', COL.fuelFlow);
[~, motPVal]     = kpiTile(tileGrid, COL, 'MOTOR LOAD', '%', COL.elecFlow);
[~, sysEffVal]   = kpiTile(tileGrid, COL, 'SYSTEM EFF', '%', COL.navy);

stepperOuter = card(midCol, COL);
stepperOuter.Layout.Row = 2;
stepperGrid = uigridlayout(stepperOuter, [2 1]);
stepperGrid.RowHeight = {14, '1x'};
stepperGrid.BackgroundColor = COL.card;
uilabel(stepperGrid, 'Text','MISSION PHASE', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
stepperStepsGrid = uigridlayout(stepperGrid, [1 5]);
stepperStepsGrid.BackgroundColor = COL.card;
stepperStepsGrid.Padding = [2 0 2 0];
stepperStepsGrid.ColumnSpacing = 2;

powOuter = card(midCol, COL);
powOuter.Layout.Row = 3;
powGrid = uigridlayout(powOuter, [5 1]);
powGrid.RowHeight = {16, 44, 16, 16, '1x'};
powGrid.RowSpacing = 2;
powGrid.BackgroundColor = COL.card;
uilabel(powGrid, 'Text','POWER DISTRIBUTION + EMS', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
splitAx = uiaxes(powGrid);
splitAx.XLim = [0 100]; splitAx.YLim = [0 1];
splitAx.XTick = []; splitAx.YTick = [];
splitAx.Box = 'off'; splitAx.Color = COL.card;
splitAx.XColor = 'none'; splitAx.YColor = 'none';
hold(splitAx,'on');
splitLabel  = uilabel(powGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',8.5);
energyLabel = uilabel(powGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',8.5);

modeGrid = uigridlayout(powGrid, [1 2]);
modeGrid.ColumnWidth = {'1x','1x'};
modeGrid.Padding = [0 0 0 0];
modeGrid.BackgroundColor = COL.card;

thermalLampPanel = uipanel(modeGrid, 'BackgroundColor',[0.92 0.92 0.92], 'BorderType','line', 'BorderColor',COL.cardEdge);
tlg = uigridlayout(thermalLampPanel, [1 2]);
tlg.ColumnWidth = {20, '1x'}; tlg.BackgroundColor = [0.92 0.92 0.92]; tlg.Padding = [3 1 3 1];
thermalLampDot = uilabel(tlg, 'Text',char(9679), 'FontSize',16, 'FontColor',[0.7 0.7 0.7], 'HorizontalAlignment','center');
uilabel(tlg, 'Text','THERMAL', 'FontWeight','bold', 'FontSize',8.5, 'FontColor',COL.navy);

electricLampPanel = uipanel(modeGrid, 'BackgroundColor',[0.92 0.92 0.92], 'BorderType','line', 'BorderColor',COL.cardEdge);
elg = uigridlayout(electricLampPanel, [1 2]);
elg.ColumnWidth = {20, '1x'}; elg.BackgroundColor = [0.92 0.92 0.92]; elg.Padding = [3 1 3 1];
electricLampDot = uilabel(elg, 'Text',char(9679), 'FontSize',16, 'FontColor',[0.7 0.7 0.7], 'HorizontalAlignment','center');
uilabel(elg, 'Text','ELECTRIC', 'FontWeight','bold', 'FontSize',8.5, 'FontColor',COL.navy);

%% ---- RIGHT ----
rightCol = uigridlayout(content, [3 1]);
rightCol.RowHeight = {'1.30x', '1.05x', '0.85x'};
rightCol.RowSpacing = 5;
rightCol.BackgroundColor = COL.bg;

bmsOuter = card(rightCol, COL);
bmsOuter.Layout.Row = 1;
bmsGrid = uigridlayout(bmsOuter, [4 1]);
bmsGrid.RowHeight = {16, '1x', 130, 48};
bmsGrid.RowSpacing = 2;
bmsGrid.BackgroundColor = COL.card;

bmsHdr = uigridlayout(bmsGrid, [1 2]);
bmsHdr.ColumnWidth = {'1x', 100};
bmsHdr.BackgroundColor = COL.card;
uilabel(bmsHdr, 'Text','BMS – BATTERY HEALTH', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
bmsVerdictLbl = uilabel(bmsHdr, 'Text','', 'FontWeight','bold', 'FontSize',10, 'HorizontalAlignment','right');

bmsTiles = uigridlayout(bmsGrid, [2 3]);
bmsTiles.BackgroundColor = COL.card;
bmsTiles.Padding = [0 0 0 0];
bmsTiles.RowSpacing = 2; bmsTiles.ColumnSpacing = 2;
[~, sohVal]   = bmsTile(bmsTiles, COL, 'STATE OF HEALTH', '%',   COL.green);
[~, packVVal] = bmsTile(bmsTiles, COL, 'PACK VOLTAGE',    'V',   COL.elecFlow);
[~, packIVal] = bmsTile(bmsTiles, COL, 'PACK CURRENT',    'A',   COL.elecFlow);
[~, crateVal] = bmsTile(bmsTiles, COL, 'C-RATE',          'C',   COL.amber);
[~, ptempVal] = bmsTile(bmsTiles, COL, 'PACK TEMP',       'degC',COL.red);
[~, efcVal]   = bmsTile(bmsTiles, COL, 'EQUIV. CYCLES',   'EFC', COL.navy);

bmsPlots = uigridlayout(bmsGrid, [1 2]);
bmsPlots.BackgroundColor = COL.card;
bmsPlots.Padding = [0 0 0 0];
bmsPlots.ColumnSpacing = 4;
tempAx  = uiaxes(bmsPlots); title(tempAx, 'Pack temperature (°C)', 'FontSize',8.5, 'Color',COL.navy);
crateAx = uiaxes(bmsPlots); title(crateAx,'C-rate vs limits',     'FontSize',8.5, 'Color',COL.navy);
for a = [tempAx crateAx]
    a.Color = COL.card; a.XColor = COL.navySoft; a.YColor = COL.navySoft;
    a.GridColor = COL.cardEdge; a.GridAlpha = 0.85; a.Box = 'off'; a.FontSize = 7.5;
    hold(a,'on');
end
bmsLimitLbl = uilabel(bmsGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',7.5, 'WordWrap','on', 'VerticalAlignment','top');

endOuter = card(rightCol, COL);
endOuter.Layout.Row = 2;
endGrid = uigridlayout(endOuter, [4 1]);
endGrid.RowHeight = {15, '1x', 12, 12};
endGrid.RowSpacing = 2;
endGrid.BackgroundColor = COL.card;
uilabel(endGrid, 'Text','ENDURANCE BUILD-UP & SENSITIVITY', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',10);
endPlots = uigridlayout(endGrid, [1 2]);
endPlots.BackgroundColor = COL.card;
endPlots.Padding = [0 0 0 0];
endPlots.ColumnSpacing = 4;
accrAx = uiaxes(endPlots); title(accrAx,'Endurance vs fuel burnt', 'FontSize',8.5, 'Color',COL.navy);
sweepAx = uiaxes(endPlots); title(sweepAx,'Endurance vs battery capacity', 'FontSize',8.5, 'Color',COL.navy);
for a = [accrAx sweepAx]
    a.Color = COL.card; a.XColor = COL.navySoft; a.YColor = COL.navySoft;
    a.GridColor = COL.cardEdge; a.GridAlpha = 0.85; a.Box = 'off'; a.FontSize = 7.5;
    hold(a,'on');
end
endLbl1 = uilabel(endGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',8);
endLbl2 = uilabel(endGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',8);

emsOuter = card(rightCol, COL);
emsOuter.Layout.Row = 3;
emsGrid = uigridlayout(emsOuter, [3 1]);
emsGrid.RowHeight = {14, '1x', 14};
emsGrid.BackgroundColor = COL.card;
emsGrid.Padding = [5 3 5 3];
uilabel(emsGrid, 'Text','EMS – ENERGY MANAGEMENT', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',9.5);
emsDetailLbl = uilabel(emsGrid, 'Text','', 'FontSize',8, 'FontColor',COL.navySoft, 'WordWrap','on', 'VerticalAlignment','top');
emsSrcLbl = uilabel(emsGrid, 'Text','Source: Hybrid | Aux: 6.0 kW (External Systems)', ...
    'FontSize',8.5, 'FontColor',COL.navy, 'FontWeight','bold');

%% ================= TRANSPORT =================
transportOuter = card(mainGrid, COL);
transportOuter.Layout.Row = 6;
tGrid = uigridlayout(transportOuter, [2 1]);
tGrid.RowHeight = {'1x', 14};
tGrid.RowSpacing = 2;
tGrid.Padding = [10 4 10 3];
tGrid.BackgroundColor = COL.card;

ctrlRow = uigridlayout(tGrid, [1 6]);
ctrlRow.ColumnWidth = {95, 130, 160, 12, '1x', 190};
ctrlRow.ColumnSpacing = 10;
ctrlRow.BackgroundColor = COL.card;

playBtn = uibutton(ctrlRow, 'Text','> Play', 'FontSize',12, 'FontWeight','bold', ...
    'BackgroundColor',COL.navy, 'FontColor',[1 1 1], 'ButtonPushedFcn', @(~,~) togglePlay());

phaseLabel = uilabel(ctrlRow, 'Text','', 'FontColor',COL.amber, 'FontWeight','bold', 'FontSize',11);

speedPanel = uigridlayout(ctrlRow,[1 2]);
speedPanel.ColumnWidth = {40, '1x'};
speedPanel.BackgroundColor = COL.card;
speedPanel.Padding = [0 0 0 0];
uilabel(speedPanel,'Text','Speed', 'FontColor',COL.navySoft, 'FontSize',9);
speedSlider = uislider(speedPanel, 'Limits',[10 2000], 'Value',500, ...
    'MajorTicks',[10 1000 2000], 'MajorTickLabels',{'','',''}, 'FontColor',COL.navySoft);

uilabel(ctrlRow, 'Text','');

timeSlider = uislider(ctrlRow, 'Limits',[0 1], 'Value',0, 'MajorTickLabels',{}, 'FontColor',COL.navySoft);
timeLabel = uilabel(ctrlRow, 'Text','Mission time: 0 min', 'FontColor',COL.navy, 'FontWeight','bold', 'FontSize',10, 'HorizontalAlignment','right');

uilabel(tGrid, 'Text','All inputs (including cruise speed) update the physics model in real time. Infeasible designs show a physics-based recommended battery size.', ...
    'FontColor',COL.navySoft, 'FontSize',7.5);

%% ---- State ----
simData = []; frameIdx = 1; isPlaying = false;
playTimer = timer('ExecutionMode','fixedSpacing', 'Period',0.15, 'TimerFcn', @(~,~) advanceFrame());

psoParams = struct('low',[0 0 30 60], 'med',[25 50 75], 'high',[40 70 100 100], ...
                   'outCharge',[0 50 100], 'outNeutral',[-20 0 20], 'outDischarge',[-100 -50 0]);

scenePathLine=[]; sceneMarker=[]; sceneWindArrow=[]; scenePhaseLbl=[];
splitRectTh=[]; splitRectEl=[]; splitTxtTh=[]; splitTxtEl=[];
tempCursor=[]; crateCursor=[]; accrMarker=[]; sweepMarker=[];
flowArtists = struct(); stepperArtists = struct();

engSlider.ValueChangedFcn     = @(~,~) onDesignChange();
battSlider.ValueChangedFcn    = @(~,~) onDesignChange();
radSlider.ValueChangedFcn     = @(~,~) findSmallestFeasible();
headSlider.ValueChangedFcn    = @(~,~) findSmallestFeasible();
tailSlider.ValueChangedFcn    = @(~,~) findSmallestFeasible();
altSlider.ValueChangedFcn     = @(~,~) findSmallestFeasible();
spdSlider.ValueChangedFcn     = @(~,~) onDesignChange();
payloadSlider.ValueChangedFcn = @(~,~) onDesignChange();
mtowSlider.ValueChangedFcn    = @(~,~) onDesignChange();
chemDD.ValueChangedFcn        = @(~,~) onPowerCoreChange();
motorDD.ValueChangedFcn       = @(~,~) onPowerCoreChange();
timeSlider.ValueChangedFcn    = @(~,~) onScrub();
fig.CloseRequestFcn           = @(~,~) cleanupAndClose();

drawStaticFlowDiagram();
drawStaticStepper();
drawStaticSplitBar();

allAxes = findall(fig, 'Type', 'axes');
for k = 1:numel(allAxes)
    try
        allAxes(k).Toolbar.Visible = 'off';
        allAxes(k).Interactions = [];
    catch
    end
end

drawnow;
findSmallestFeasible();

%% ================= CALLBACKS =================
    function idx = chemIndex()
        idx = find(strcmp({CHEM.name}, chemDD.Value), 1);
    end
    function idx = motorIndex()
        idx = find(strcmp({MOTORCFG.name}, motorDD.Value), 1);
    end

    function onPowerCoreChange()
        chemNoteLbl.Text = CHEM(chemIndex()).maturity;
        motorNoteLbl.Text = MOTORCFG(motorIndex()).note;
        findSmallestFeasible();
    end

    function onDesignChange()
        stopPlay();
        eng     = round(engSlider.Value);
        batt    = round(battSlider.Value*2)/2;
        rad     = round(radSlider.Value/5)*5;
        headwind= round(headSlider.Value);
        tailwind= round(tailSlider.Value);
        alt     = round(altSlider.Value/500)*500;
        cruiseSpd = round(spdSlider.Value/5)*5;
        payload = round(payloadSlider.Value);
        mtow    = round(mtowSlider.Value);
        ci = chemIndex(); mi = motorIndex();

        engValLbl.Text     = sprintf('%d kW', eng);
        battValLbl.Text    = sprintf('%.1f kWh', batt);
        radValLbl.Text     = sprintf('%d km', rad);
        headValLbl.Text    = sprintf('%d km/h', headwind);
        tailValLbl.Text    = sprintf('%d km/h', tailwind);
        altValLbl.Text     = sprintf('%d m', alt);
        spdValLbl.Text     = sprintf('%d km/h', cruiseSpd);
        payloadValLbl.Text = sprintf('%d kg', payload);
        mtowValLbl.Text    = sprintf('%d kg', mtow);

        simData = precomputeMission(eng, batt, rad, 10, CFG, headwind, tailwind, alt, ...
            CHEM(ci), MOTORCFG(mi), psoParams, payload, mtow, cruiseSpd);
        frameIdx = 1;

        redrawMissionPlots();
        redrawBMSPlots();
        redrawEndurancePlots(eng, batt, rad, CHEM(ci), MOTORCFG(mi), cruiseSpd);

        tmax = max(0.1, max(simData.t)/60);
        timeSlider.Limits = [0 tmax];
        timeSlider.Value = 0;
        timeSlider.MajorTicks = linspace(0, tmax, 6);
        timeSlider.MajorTickLabels = repmat({''}, 1, 6);

        if MOTORCFG(mi).count == 1
            rtbLbl.Text = 'Single motor: no redundancy. Motor failure = total loss of thrust.';
            rtbLbl.FontColor = COL.navySoft;
        else
            if simData.feasible
                rtb = checkMotorOutRTB(simData, MOTORCFG(mi));
                if rtb.pass
                    rtbLbl.Text = sprintf('Twin motor: RTB PASS. Surviving motor (%.0f%%) can complete return (SoC at failure %.0f%%).', ...
                        100*MOTORCFG(mi).out_frac, rtb.SoC_at_failure*100);
                    rtbLbl.FontColor = COL.green;
                else
                    rtbLbl.Text = 'Twin motor: RTB FAIL – surviving motor cannot recover from end-of-loiter failure.';
                    rtbLbl.FontColor = COL.red;
                end
            else
                rtbLbl.Text = 'Twin motor: RTB not evaluated – base mission already infeasible.';
                rtbLbl.FontColor = COL.red;
            end
        end

        if simData.feasible
            summaryLabel.Text = sprintf('%s | %.1f h | Quiet %.0f min | Payload %d kg | Cruise %d km/h | SpecE %.0f Wh/kg', ...
                strtrim(strtok(CHEM(ci).name,'(')), simData.total_hr, simData.quiet_min, payload, cruiseSpd, CHEM(ci).specE);
            summaryLabel.FontColor = COL.green;
            statusBigLabel.Text = 'FEASIBLE';
            statusBigLabel.FontColor = COL.green;
        else
            recBatt = recommendBattery(eng, rad, CFG, headwind, tailwind, alt, CHEM(ci), MOTORCFG(mi), payload, mtow, cruiseSpd);
            summaryLabel.Text = sprintf('%s | Partial endurance %.2f h | Recommended battery ≥ %.1f kWh', ...
                simData.failReason, simData.total_hr, recBatt);
            summaryLabel.FontColor = COL.red;
            statusBigLabel.Text = 'INFEASIBLE';
            statusBigLabel.FontColor = COL.red;
            endLbl1.Text = sprintf('Partial mission endurance to failure: %.2f h | Recommended battery: %.1f kWh', ...
                simData.total_hr, recBatt);
        end

        emsQuickLbl.Text = sprintf('Hybrid | Aux %.1f kW | System Eff %.1f%% | Cruise %d km/h', ...
            CFG.aux_power_kW, mean(simData.eff), cruiseSpd);
        emsDetailLbl.Text = sprintf(['Energy source: Hybrid (turboshaft + battery).\n' ...
            'External Systems (avionics/instruments): %.1f kW continuous.\n' ...
            'Thermal share: %.0f%% | Electric share: %.0f%%.\n' ...
            'Battery: %.0f Wh/kg | Pack mass: %.0f kg | Cruise speed: %d km/h'], ...
            CFG.aux_power_kW, simData.thermShare_tot, 100-simData.thermShare_tot, ...
            CHEM(ci).specE, simData.BMS.mass_kg, cruiseSpd);
        emsSrcLbl.Text = sprintf('Source: Hybrid | Aux: %.1f kW (External Systems Power)', CFG.aux_power_kW);

        updateFrame();
    end

    function rec = recommendBattery(eng, rad, CFG, hw, tw, alt, chem, motor, payload, mtow, cruiseSpd)
        for b = 8:0.5:55
            s = precomputeMission(eng, b, rad, 25, CFG, hw, tw, alt, chem, motor, psoParams, payload, mtow, cruiseSpd);
            nonLoiter = estimateNonLoiter(rad, hw, tw, alt, cruiseSpd);
            if s.feasible && (s.total_hr*3600 - nonLoiter) >= 300
                rec = b; return;
            end
        end
        rec = 55;
    end

    function t = estimateNonLoiter(rad, hw, tw, alt, cruiseSpd)
        gs_out = max(10, cruiseSpd - hw);
        gs_back = cruiseSpd + tw;
        t = 15 + alt/5 + (rad/gs_out + rad/gs_back)*3600 + 300;
    end

    function redrawMissionPlots()
        cla(sceneAx); hold(sceneAx,'on');
        alt_km = simData.alt/1000; rng = simData.range; crs = simData.cross;
        gx = [min(rng)-2 max(rng)+2]; gy = [-3 3];
        [GX,GY] = meshgrid(gx,gy); GZ = zeros(size(GX));
        surf(sceneAx, GX, GY, GZ, 'FaceColor',[0.90 0.92 0.90], 'FaceAlpha',0.5, 'EdgeColor','none');
        scenePathLine = plot3(sceneAx, rng, crs, alt_km, '-', 'Color',[0.55 0.62 0.72], 'LineWidth',1.5);
        sceneMarker = plot3(sceneAx, rng(1), crs(1), alt_km(1), '^', 'MarkerSize',11, ...
            'MarkerFaceColor',COL.amber, 'MarkerEdgeColor',COL.navy, 'LineWidth',1.1);
        sceneWindArrow = quiver3(sceneAx, rng(1), crs(1), alt_km(1), 0, 0, 0, ...
            'Color',COL.red, 'LineWidth',1.6, 'MaxHeadSize',2, 'AutoScale','off');
        scenePhaseLbl = text(sceneAx, rng(1), crs(1), alt_km(1), '', 'FontSize',7.5, ...
            'FontWeight','bold', 'Color',COL.navy, 'VerticalAlignment','bottom');
        xlabel(sceneAx,'Range (km)','Color',COL.navySoft,'FontSize',7.5);
        ylabel(sceneAx,'Cross-range (km)','Color',COL.navySoft,'FontSize',7.5);
        zlabel(sceneAx,'Altitude (km)','Color',COL.navySoft,'FontSize',7.5);
        zlim(sceneAx, [0, max(0.5, max(alt_km)*1.15)]);
        grid(sceneAx,'on');
    end

    function drawStaticSplitBar()
        rectangle(splitAx, 'Position',[0 0.15 100 0.7], 'FaceColor',[0.93 0.94 0.96], 'EdgeColor','none');
        splitRectTh = rectangle(splitAx, 'Position',[0 0.15 50 0.7], 'FaceColor',COL.fuelFlow, 'EdgeColor','none');
        splitRectEl = rectangle(splitAx, 'Position',[50 0.15 50 0.7], 'FaceColor',COL.elecFlow, 'EdgeColor','none');
        splitTxtTh = text(splitAx, 2, 0.5, '', 'FontSize',8.5, 'FontWeight','bold', 'Color',[1 1 1], ...
            'HorizontalAlignment','left', 'VerticalAlignment','middle');
        splitTxtEl = text(splitAx, 98, 0.5, '', 'FontSize',8.5, 'FontWeight','bold', 'Color',[1 1 1], ...
            'HorizontalAlignment','right', 'VerticalAlignment','middle');
    end

    function redrawBMSPlots()
        cla(tempAx); cla(crateAx); hold(tempAx,'on'); hold(crateAx,'on');
        tm = simData.t(:)/60; B = simData.BMS;
        mi = 1:max(1,round(numel(tm)/50)):numel(tm);
        plot(tempAx, tm, simData.packT, '-', 'Color',COL.red, 'LineWidth',1.5, 'Marker','.', 'MarkerSize',4, 'MarkerIndices',mi);
        plot(tempAx, tm, simData.ambT,  '--', 'Color',[0.55 0.60 0.68], 'LineWidth',1.0);
        yline_(tempAx, B.T_warn_C, COL.amber, tm); yline_(tempAx, B.T_lowWarn_C, COL.elecFlow, tm);
        tempCursor = plot(tempAx, [tm(1) tm(1)], [-1e4 1e4], '-', 'Color',COL.navy, 'LineWidth',1.0);
        ylim(tempAx, [min(-8, min(simData.ambT)-4), max(48, max(simData.packT)+4)]);
        if numel(tm)>1, xlim(tempAx,[0 max(tm)]); end
        xlabel(tempAx,'min','Color',COL.navySoft,'FontSize',7.5); grid(tempAx,'on');

        plot(crateAx, tm, simData.C_rate, '-', 'Color',COL.elecFlow, 'LineWidth',1.5, 'Marker','.', 'MarkerSize',4, 'MarkerIndices',mi);
        yline_(crateAx, B.C_cont_max, COL.amber, tm); yline_(crateAx, B.C_peak_max, COL.red, tm);
        crateCursor = plot(crateAx, [tm(1) tm(1)], [-1e4 1e4], '-', 'Color',COL.navy, 'LineWidth',1.0);
        ylim(crateAx, [0 max(B.C_peak_max*1.2, max(simData.C_rate)*1.12)]);
        if numel(tm)>1, xlim(crateAx,[0 max(tm)]); end
        xlabel(crateAx,'min','Color',COL.navySoft,'FontSize',7.5); grid(crateAx,'on');

        bmsVerdictLbl.Text = simData.bmsVerdict;
        switch simData.bmsVerdict
            case 'NOMINAL', bmsVerdictLbl.FontColor = COL.green;
            case 'CAUTION', bmsVerdictLbl.FontColor = COL.amber;
            otherwise,      bmsVerdictLbl.FontColor = COL.red;
        end
        bmsLimitLbl.Text = sprintf('Pack %dS%dP | %.0f Ah | %.0f V | R=%.3f Ω | %.0f kg | Peak %.2f C (lim %.1f/%.1f) | %.1f–%.1f °C | DoD %.0f%% | EFC %.3f → ~%.0f sorties | %s', ...
            B.nS, B.nP, B.Ah_pack, B.V_nom, B.R_pack, B.mass_kg, ...
            simData.peakC, B.C_cont_max, B.C_peak_max, simData.minT, simData.peakT, ...
            simData.DoD, simData.EFC_total, simData.sorties_to_EOL, simData.bmsReason);
    end

    function redrawEndurancePlots(eng, batt, rad, chem, motor, cruiseSpd)
        cla(accrAx); hold(accrAx,'on');
        mi = 1:max(1,round(numel(simData.t)/50)):numel(simData.t);
        plot(accrAx, simData.fuelUsed, simData.t/3600, '-', 'Color',COL.teal, 'LineWidth',1.7, ...
            'Marker','.', 'MarkerSize',4, 'MarkerIndices',mi);
        accrMarker = plot(accrAx, simData.fuelUsed(1), simData.t(1)/3600, 'o', 'MarkerSize',6, ...
            'MarkerFaceColor',COL.navy, 'MarkerEdgeColor','none');
        xlabel(accrAx,'Fuel burnt (kg)','Color',COL.navySoft,'FontSize',7.5);
        ylabel(accrAx,'Endurance (h)','Color',COL.navySoft,'FontSize',7.5);
        grid(accrAx,'on');
        xlim(accrAx, [0 max(1, simData.fuel0*1.05)]);
        ylim(accrAx, [0 max(0.4, simData.total_hr*1.15)]);

        cla(sweepAx);
        legend(sweepAx,'off');
        hold(sweepAx,'on');

        hLeg = gobjects(0);
        legStr = {};

        if CFG.run_sweep
            sw = enduranceSweep(eng, rad, CFG, chem, motor, psoParams, ...
                round(payloadSlider.Value), round(mtowSlider.Value), cruiseSpd);
            ok = (sw.feasible == 1);

            if any(ok)
                h1 = plot(sweepAx, sw.batt(ok), sw.hr(ok), '-o', ...
                    'Color',COL.teal, 'LineWidth',1.4, 'MarkerFaceColor',COL.teal, 'MarkerSize',3.5);
                hLeg(end+1) = h1; legStr{end+1} = 'Endurance';
            end
            if any(~ok)
                h2 = plot(sweepAx, sw.batt(~ok), zeros(1,sum(~ok)), 'x', ...
                    'Color',COL.red, 'LineWidth',1.4, 'MarkerSize',6);
                hLeg(end+1) = h2; legStr{end+1} = 'Infeasible';
            end
            h3 = plot(sweepAx, batt, simData.total_hr, 'p', ...
                'MarkerSize',11, 'MarkerFaceColor',COL.amber, 'MarkerEdgeColor',COL.navy, 'LineWidth',1.0);
            hLeg(end+1) = h3; legStr{end+1} = 'Current';
            sweepMarker = h3;

            if ~isempty(hLeg)
                legend(hLeg, legStr, 'Location','south', 'FontSize',6.5, 'Box','off', 'TextColor',COL.navySoft);
            end
            ylim(sweepAx, [0 max(0.8, max([sw.hr(ok) simData.total_hr 0.1])*1.2)]);
            xlim(sweepAx, [min(sw.batt)-1 max(sw.batt)+1]);
        else
            text(sweepAx, 0.5, 0.5, 'Sweep disabled', 'Units','normalized', ...
                'HorizontalAlignment','center', 'FontSize',8, 'Color',COL.navySoft);
        end
        xlabel(sweepAx,'Battery (kWh)','Color',COL.navySoft,'FontSize',7.5);
        ylabel(sweepAx,'Endurance (h)','Color',COL.navySoft,'FontSize',7.5);
        grid(sweepAx,'on');

        if simData.feasible
            endLbl2.Text = sprintf('Pure-ICE baseline: %.1f h. Hybrid trades %.1f h for %.0f min quiet operation.', ...
                simData.baseline.hr, simData.baseline.hr - simData.total_hr, simData.quiet_min);
        end
    end

    function togglePlay()
        if isPlaying, stopPlay();
        else
            if isempty(simData) || frameIdx >= length(simData.t)
                frameIdx = 1; timeSlider.Value = simData.t(1)/60; updateFrame();
            end
            isPlaying = true; playBtn.Text = '|| Pause'; start(playTimer);
        end
    end

    function stopPlay()
        isPlaying = false; playBtn.Text = '> Play';
        if isvalid(playTimer) && strcmp(playTimer.Running,'on'), stop(playTimer); end
    end

    function advanceFrame()
        if isempty(simData) || frameIdx >= length(simData.t), stopPlay(); return; end
        newSimTime = simData.t(frameIdx) + playTimer.Period * speedSlider.Value;
        idx = find(simData.t >= newSimTime, 1, 'first');
        if isempty(idx)
            frameIdx = length(simData.t); updateFrame(); stopPlay();
        else
            frameIdx = idx; timeSlider.Value = min(timeSlider.Limits(2), simData.t(frameIdx)/60); updateFrame();
        end
    end

    function findSmallestFeasible()
        stopPlay();
        rad = round(radSlider.Value/5)*5;
        headwind = round(headSlider.Value); tailwind = round(tailSlider.Value);
        alt = round(altSlider.Value/500)*500;
        cruiseSpd = round(spdSlider.Value/5)*5;
        payload = round(payloadSlider.Value); mtow = round(mtowSlider.Value);
        ci = chemIndex(); mi = motorIndex();
        chem = CHEM(ci); motor = MOTORCFG(mi);

        nonLoiter = estimateNonLoiter(rad, headwind, tailwind, alt, cruiseSpd);
        MIN_LOITER_S = 300;

        engine_opts = 40:2:200;
        batt_opts   = 8:1:50;
        bestMass = Inf; bestEng = engSlider.Value; bestBatt = battSlider.Value; found = false;

        findFeasibleBtn.Text = 'Searching...'; findFeasibleBtn.Enable = 'off'; drawnow;

        for ie = 1:numel(engine_opts)
            for ib = 1:numel(batt_opts)
                s = precomputeMission(engine_opts(ie), batt_opts(ib), rad, 25, CFG, ...
                    headwind, tailwind, alt, chem, motor, psoParams, payload, mtow, cruiseSpd);
                if s.feasible && (s.total_hr*3600 - nonLoiter) >= MIN_LOITER_S
                    mass_try = engine_opts(ie)*0.8 + (batt_opts(ib)*1000/chem.specE);
                    if mass_try < bestMass
                        bestMass = mass_try; bestEng = engine_opts(ie); bestBatt = batt_opts(ib); found = true;
                    end
                    break
                end
            end
        end

        findFeasibleBtn.Text = 'Find Smallest Feasible Propulsion'; findFeasibleBtn.Enable = 'on';

        if found
            engSlider.Value = bestEng; battSlider.Value = bestBatt;
        else
            engSlider.Value = max(engine_opts); battSlider.Value = max(batt_opts);
            uialert(fig, sprintf('No feasible design (≥5 min loiter) found inside current limits at %d km / %d km/h cruise.', rad, cruiseSpd), ...
                'Auto-Sizer');
        end
        onDesignChange();
    end

    function onScrub()
        stopPlay();
        [~, idx] = min(abs(simData.t/60 - timeSlider.Value));
        frameIdx = idx; updateFrame();
    end

    function runPSOOptimizer()
        psoBtn.Text = 'PSO running...'; psoBtn.Enable = 'off'; drawnow;
        nVar = 6; lb = [20 40 15 60 30 55]; ub = [40 70 40 90 55 85];
        nPart = 8; nIter = 10; w = 0.7; c1 = 1.4; c2 = 1.4;
        X = lb + rand(nPart,nVar).*(ub-lb); V = zeros(nPart,nVar);
        pBest = X; pBestFit = -inf(nPart,1); gBest = X(1,:); gBestFit = -inf;

        eng = round(engSlider.Value); batt = round(battSlider.Value*2)/2;
        rad = round(radSlider.Value/5)*5; alt = round(altSlider.Value/500)*500;
        cruiseSpd = round(spdSlider.Value/5)*5;
        payload = round(payloadSlider.Value); mtow = round(mtowSlider.Value);
        ci = chemIndex(); mi = motorIndex();

        for it = 1:nIter
            for p = 1:nPart
                tmp = psoParams;
                tmp.low = [0 0 X(p,1) X(p,2)]; tmp.med = [X(p,3) 50 X(p,4)]; tmp.high = [X(p,5) X(p,6) 100 100];
                s = precomputeMission(eng, batt, rad, 40, CFG, 0, 0, alt, CHEM(ci), MOTORCFG(mi), tmp, payload, mtow, cruiseSpd);
                fit = s.quiet_min*0.6 + s.total_hr*40;
                if ~s.feasible, fit = fit - 200; end
                if fit > pBestFit(p), pBestFit(p) = fit; pBest(p,:) = X(p,:); end
                if fit > gBestFit, gBestFit = fit; gBest = X(p,:); end
            end
            for p = 1:nPart
                V(p,:) = w*V(p,:) + c1*rand*(pBest(p,:)-X(p,:)) + c2*rand*(gBest-X(p,:));
                X(p,:) = min(ub, max(lb, X(p,:)+V(p,:)));
            end
        end
        psoParams.low = [0 0 gBest(1) gBest(2)];
        psoParams.med = [gBest(3) 50 gBest(4)];
        psoParams.high = [gBest(5) gBest(6) 100 100];
        psoBtn.Text = 'Run PSO Fuzzy Optimizer'; psoBtn.Enable = 'on';
        onDesignChange();
        uialert(fig, 'PSO finished – optimised fuzzy membership written into EMS.', 'PSO Complete');
    end

    function updateFrame()
        if isempty(simData), return; end
        i = frameIdx; tmin = simData.t(i)/60;

        r_i = simData.range(i); c_i = simData.cross(i); a_i = simData.alt(i)/1000;
        set(sceneMarker, 'XData', r_i, 'YData', c_i, 'ZData', a_i);
        set(scenePhaseLbl, 'Position', [r_i, c_i, a_i], 'String', sprintf('  %s | %.0fm', simData.phaseName{i}, simData.alt(i)));
        pname = simData.phaseName{i};
        windVec = [0 0 0];
        if contains(pname, 'Cruise-Out'), windVec = [-headSlider.Value/50, 0, 0];
        elseif contains(pname, 'Cruise-Back'), windVec = [-tailSlider.Value/50, 0, 0]; end
        set(sceneWindArrow, 'XData', r_i, 'YData', c_i, 'ZData', a_i, 'UData', windVec(1), 'VData', windVec(2), 'WData', windVec(3));

        airspeedVal.Text = sprintf('%.0f', simData.airspeed(i));
        altVal.Text      = sprintf('%.0f', max(0,simData.alt(i)));
        socVal.Text      = sprintf('%.0f', simData.SoC(i)*100);
        fuelVal.Text     = sprintf('%.1f', max(0,simData.fuel(i)));
        fuelRateVal.Text = sprintf('%.1f', simData.fuelRate(i));
        fuelUsedVal.Text = sprintf('%.1f', simData.fuelUsed(i));
        engPVal.Text     = sprintf('%.0f', min(100,simData.engPct(i)));
        motPVal.Text     = sprintf('%.0f', min(100,simData.motorPct(i)));
        sysEffVal.Text   = sprintf('%.1f', simData.eff(i));

        sohVal.Text   = sprintf('%.3f', simData.SoH(i));
        packVVal.Text = sprintf('%.0f', simData.packV(i));
        packIVal.Text = sprintf('%.0f', simData.packI(i));
        crateVal.Text = sprintf('%.2f', simData.C_rate(i));
        ptempVal.Text = sprintf('%.1f', simData.packT(i));
        efcVal.Text   = sprintf('%.3f', simData.EFC(i));

        updateStepper(simData.phaseIdx(i));
        updateFlowDiagram(i);

        if ~isempty(tempCursor) && isvalid(tempCursor), set(tempCursor, 'XData', [tmin tmin]); end
        if ~isempty(crateCursor) && isvalid(crateCursor), set(crateCursor, 'XData', [tmin tmin]); end
        set(accrMarker, 'XData', simData.fuelUsed(i), 'YData', simData.t(i)/3600);

        th = max(0, min(100, simData.thermShare(i))); el = 100 - th;
        set(splitRectTh, 'Position', [0 0.15 max(0.01,th) 0.7]);
        set(splitRectEl, 'Position', [th 0.15 max(0.01,el) 0.7]);
        set(splitTxtTh, 'String', sprintf('THERMAL %.0f%%', th), 'Color', ternary(th>22,[1 1 1],COL.navy));
        if el >= 18
            set(splitTxtEl, 'String', sprintf('%.0f%% ELECTRIC', el), 'Position',[98 0.5 0], 'HorizontalAlignment','right', 'Color',[1 1 1]);
        else
            set(splitTxtEl, 'String', sprintf('%.0f%% elec', el), 'Position',[min(97,th+2) 0.5 0], 'HorizontalAlignment','left', 'Color',COL.navy);
        end

        splitLabel.Text = sprintf('Engine %.1f kW + Battery %.1f kW → %.1f kW shaft + %.1f kW external systems', ...
            simData.Peng(i), simData.Pbatt(i), simData.Pdem(i), CFG.aux_power_kW);
        energyLabel.Text = sprintf('Cumulative: %.1f kWh thermal | %.1f kWh battery | %.1f kWh recharged | overall eff %.1f%%', ...
            simData.E_th_cum(i), simData.E_bo_cum(i), simData.E_bi_cum(i), simData.eff(i));

        if simData.Pbatt(i) > 0.01
            set(electricLampDot, 'FontColor', [0.15 0.75 0.30]);
            set(thermalLampDot,  'FontColor', [0.7 0.7 0.7]);
        else
            set(thermalLampDot,  'FontColor', [0.90 0.55 0.10]);
            set(electricLampDot, 'FontColor', [0.7 0.7 0.7]);
        end

        if simData.feasible
            endLbl1.Text = sprintf('Elapsed %.2f h of %.2f h | projection %.2f h | productivity %.3f h/kg', ...
                simData.t(i)/3600, simData.total_hr, simData.endurProj(i), simData.endurRate(i));
        end

        phaseLabel.Text = simData.phaseName{i};
        timeLabel.Text  = sprintf('Mission time: %.1f min (%.2f h)', tmin, simData.t(i)/3600);
    end

    function drawStaticFlowDiagram()
        boxW = 13; boxH = 7.5; midY = 30; botY = 5;
        pos.fuel = [3  midY-boxH/2 boxW boxH];
        pos.eng  = [20 midY-boxH/2 boxW boxH];
        pos.mot  = [58 midY-boxH/2 boxW boxH];
        pos.prop = [80 midY-boxH/2 boxW boxH];
        pos.gen  = [20 botY boxW boxH];
        pos.bus  = [40 botY boxW boxH];
        pos.batt = [58 botY boxW boxH];
        pos.ext  = [80  botY-1 boxW boxH];

        drawNode(flowAx, pos.fuel, 'FUEL TANK', COL.fuelFlow, COL);
        drawNode(flowAx, pos.eng,  'TURBOSHAFT', COL.navy, COL);
        drawNode(flowAx, pos.mot,  'ASSIST MOTOR', COL.navy, COL);
        drawNode(flowAx, pos.prop, 'PROPELLER', COL.navy, COL);
        drawNode(flowAx, pos.gen,  'GENERATOR', COL.fuelFlow, COL);
        drawNode(flowAx, pos.bus,  'ELEC BUS', COL.elecFlow, COL);
        drawNode(flowAx, pos.batt, 'BATTERY', COL.elecFlow, COL);
        drawNode(flowAx, pos.ext,  'EXTERNAL SYSTEMS', COL.extSys, COL);

        flowArtists.lineFuelEng   = plot(flowAx, [pos.fuel(1)+boxW pos.eng(1)], [midY midY], '-', 'Color',COL.fuelFlow, 'LineWidth',2.0);
        flowArtists.lineMechShaft = plot(flowAx, [pos.eng(1)+boxW pos.mot(1)], [midY midY], '-', 'Color',COL.fuelFlow, 'LineWidth',2.0);
        flowArtists.lineMotProp   = plot(flowAx, [pos.mot(1)+boxW pos.prop(1)], [midY midY], '-', 'Color',COL.navy, 'LineWidth',2.0);
        text(flowAx, (pos.eng(1)+boxW+pos.mot(1))/2, midY+3.2, 'MECHANICAL', 'FontSize',6.5, ...
            'Color',COL.fuelFlow, 'HorizontalAlignment','center', 'FontWeight','bold');

        flowArtists.lineEngGen = plot(flowAx, [pos.eng(1)+boxW/2 pos.gen(1)+boxW/2], [midY-boxH/2 pos.gen(2)+boxH], '-', 'Color',COL.fuelFlow, 'LineWidth',1.4);
        flowArtists.lineGenBus = plot(flowAx, [pos.gen(1)+boxW pos.bus(1)], [botY+boxH/2 botY+boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.4);
        flowArtists.lineBusBatt= plot(flowAx, [pos.bus(1)+boxW pos.batt(1)], [botY+boxH/2 botY+boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.4);

        extMidY = botY + boxH + 2.5;
        flowArtists.lineBusExt = plot(flowAx, ...
            [pos.bus(1)+boxW/2, pos.bus(1)+boxW/2, pos.ext(1)+boxW/2, pos.ext(1)+boxW/2], ...
            [botY+boxH, extMidY, extMidY, pos.ext(2)+boxH], ...
            '-', 'Color',COL.extSys, 'LineWidth',1.8);
        text(flowAx, pos.ext(1)+boxW/2, pos.ext(2)-2.0, 'External Systems Power', 'FontSize',6, ...
            'Color',COL.extSys, 'HorizontalAlignment','center', 'FontWeight','bold');

        busMotMidY = (botY+boxH + (pos.mot(2)-boxH/2))/2;
        busMotX0 = pos.bus(1)+boxW/2; busMotX1 = pos.mot(1)+boxW/2;
        flowArtists.lineBusMot = plot(flowAx, [busMotX0 busMotX0 busMotX1 busMotX1], ...
            [botY+boxH busMotMidY busMotMidY pos.mot(2)-boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.4);
        flowArtists.arrowBusMot = patch(flowAx, busMotX1+[-1.1 1.1 0], (pos.mot(2)-boxH/2)+[0 0 1.8], COL.elecFlow, 'EdgeColor','none');

        text(flowAx, (pos.gen(1)+pos.batt(1))/2, botY-2.0, 'ELECTRICAL', 'FontSize',6.5, ...
            'Color',COL.elecFlow, 'HorizontalAlignment','center', 'FontWeight','bold');

        flowArtists.dotFuelEng   = plot(flowAx, pos.fuel(1)+boxW, midY, 'o', 'MarkerSize',6, 'MarkerFaceColor',COL.fuelFlow, 'MarkerEdgeColor','none');
        flowArtists.dotMechShaft = plot(flowAx, pos.eng(1)+boxW, midY, 'o', 'MarkerSize',6, 'MarkerFaceColor',COL.fuelFlow, 'MarkerEdgeColor','none');
        flowArtists.dotMotProp   = plot(flowAx, pos.mot(1)+boxW, midY, 'o', 'MarkerSize',6, 'MarkerFaceColor',COL.navy, 'MarkerEdgeColor','none');
        flowArtists.dotGenBus    = plot(flowAx, pos.gen(1)+boxW, botY+boxH/2, 'o', 'MarkerSize',5, 'MarkerFaceColor',COL.elecFlow, 'MarkerEdgeColor','none');
        flowArtists.dotBusBatt   = plot(flowAx, pos.bus(1)+boxW, botY+boxH/2, 'o', 'MarkerSize',5, 'MarkerFaceColor',COL.elecFlow, 'MarkerEdgeColor','none');
        flowArtists.dotBusExt    = plot(flowAx, pos.bus(1)+boxW/2, botY+boxH, 'o', 'MarkerSize',5, 'MarkerFaceColor',COL.extSys, 'MarkerEdgeColor','none');
        flowArtists.dotBusMot    = plot(flowAx, pos.bus(1)+boxW/2, botY+boxH, 'o', 'MarkerSize',5, 'MarkerFaceColor',COL.elecFlow, 'MarkerEdgeColor','none');

        flowArtists.txtEng  = text(flowAx, pos.eng(1)+boxW/2, midY+boxH/2+2.2, '', 'HorizontalAlignment','center', 'FontSize',8.5, 'FontWeight','bold', 'Color',COL.navy);
        flowArtists.txtBatt = text(flowAx, pos.batt(1)+boxW/2, pos.batt(2)-2.2, '', 'HorizontalAlignment','center', 'FontSize',8.5, 'FontWeight','bold', 'Color',COL.navy);
        flowArtists.txtMot  = text(flowAx, pos.mot(1)+boxW/2, midY-boxH/2-2.2, '', 'HorizontalAlignment','center', 'FontSize',8.5, 'FontWeight','bold', 'Color',COL.navy, 'VerticalAlignment','top');
        flowArtists.txtFuel = text(flowAx, pos.fuel(1)+boxW/2, pos.fuel(2)-2.2, '', 'HorizontalAlignment','center', 'FontSize',8.5, 'FontWeight','bold', 'Color',COL.fuelFlow);
        flowArtists.txtExt  = text(flowAx, pos.ext(1)+boxW/2, pos.ext(2)+boxH+1.5, '', 'HorizontalAlignment','center', 'FontSize',8.5, 'FontWeight','bold', 'Color',COL.extSys);

        flowArtists.pos = pos; flowArtists.midY = midY; flowArtists.botY = botY;
        flowArtists.boxW = boxW; flowArtists.boxH = boxH;
        flowArtists.busMotX0 = busMotX0; flowArtists.busMotX1 = busMotX1; flowArtists.busMotMidY = busMotMidY;
        flowArtists.extMidY = extMidY;
    end

    function updateFlowDiagram(i)
        if isempty(simData), return; end
        Peng = simData.Peng(i); Pbatt = simData.Pbatt(i);
        Pmech = simData.P_th_prop(i); Pchg = simData.P_th_chg(i);
        Passist = simData.P_b_prop(i); motorPower = simData.Pdem(i);
        Pext = CFG.aux_power_kW;
        maxP = 90;
        set(flowArtists.lineFuelEng,   'LineWidth', 1+4.5*min(1,Peng/maxP));
        set(flowArtists.lineMechShaft, 'LineWidth', 1+4.5*min(1,Pmech/maxP));
        set(flowArtists.lineMotProp,   'LineWidth', 1+4.5*min(1,motorPower/maxP));
        set(flowArtists.lineEngGen,    'LineWidth', 0.6+3.5*min(1,Pchg/maxP));
        set(flowArtists.lineGenBus,    'LineWidth', 0.6+3.5*min(1,Pchg/maxP));
        set(flowArtists.lineBusMot,    'LineWidth', 0.6+3.5*min(1,Passist/maxP));
        set(flowArtists.lineBusBatt,   'LineWidth', 0.6+3.5*min(1,abs(Pbatt)/maxP));
        set(flowArtists.lineBusExt,    'LineWidth', 1.2+2.5*min(1,Pext/12));

        frac = mod(i,18)/18;
        p = flowArtists.pos; midY = flowArtists.midY; botY = flowArtists.botY;
        boxW = flowArtists.boxW; boxH = flowArtists.boxH;
        set(flowArtists.dotFuelEng,   'XData', p.fuel(1)+boxW + frac*(p.eng(1)-p.fuel(1)-boxW), 'YData', midY);
        set(flowArtists.dotMechShaft, 'XData', p.eng(1)+boxW + frac*(p.mot(1)-p.eng(1)-boxW), 'YData', midY);
        set(flowArtists.dotMotProp,   'XData', p.mot(1)+boxW + frac*(p.prop(1)-p.mot(1)-boxW), 'YData', midY);
        set(flowArtists.dotGenBus,    'XData', p.gen(1)+boxW + frac*(p.bus(1)-p.gen(1)-boxW), 'YData', botY+boxH/2);
        if Pbatt >= 0
            set(flowArtists.dotBusBatt, 'MarkerFaceColor', COL.elecFlow, ...
                'XData', p.bus(1)+boxW + frac*(p.batt(1)-p.bus(1)-boxW), 'YData', botY+boxH/2);
        else
            set(flowArtists.dotBusBatt, 'MarkerFaceColor', COL.chgFlow, ...
                'XData', p.batt(1) - frac*(p.batt(1)-p.bus(1)-boxW), 'YData', botY+boxH/2);
        end
        x0 = p.bus(1)+boxW/2; x1 = p.ext(1)+boxW/2; ym = flowArtists.extMidY;
        yStart = botY+boxH; yEnd = p.ext(2)+boxH;
        segs = max([ym-yStart, abs(x1-x0), abs(yEnd-ym)], 1e-6);
        tot = sum(segs); s = frac*tot;
        if s <= segs(1), bx = x0; by = yStart + s;
        elseif s <= segs(1)+segs(2), bx = x0 + sign(x1-x0)*(s-segs(1)); by = ym;
        else, bx = x1; by = ym + sign(yEnd-ym)*(s-segs(1)-segs(2)); end
        set(flowArtists.dotBusExt, 'XData', bx, 'YData', by);

        x0m = flowArtists.busMotX0; x1m = flowArtists.busMotX1; ymm = flowArtists.busMotMidY;
        ySm = botY+boxH; yEm = p.mot(2)-boxH/2;
        segsm = max([ymm-ySm, x1m-x0m, yEm-ymm], 1e-6);
        totm = sum(segsm); sm = frac*totm;
        if sm <= segsm(1), bxm = x0m; bym = ySm + sm;
        elseif sm <= segsm(1)+segsm(2), bxm = x0m + (sm-segsm(1)); bym = ymm;
        else, bxm = x1m; bym = ymm + (sm-segsm(1)-segsm(2)); end
        set(flowArtists.dotBusMot, 'XData', bxm, 'YData', bym);

        set(flowArtists.txtEng,  'String', sprintf('%.0f kW', Peng));
        set(flowArtists.txtBatt, 'String', sprintf('%s%.0f kW', ternary(Pbatt>=0,'-','+'), abs(Pbatt)));
        set(flowArtists.txtMot,  'String', sprintf('+%.0f kW', Passist));
        set(flowArtists.txtFuel, 'String', sprintf('%.2f kg/h', simData.fuelRate(i)));
        set(flowArtists.txtExt,  'String', sprintf('%.1f kW', Pext));
    end

    function drawStaticStepper()
        names = {'Takeoff','Climb','Cruise','Loiter','Descent'};
        n = numel(names);
        stepperArtists.dots = gobjects(1,n);
        stepperArtists.labels = gobjects(1,n);
        for k = 1:n
            stepCol = uigridlayout(stepperStepsGrid, [2 1]);
            stepCol.Layout.Column = k;
            stepCol.RowHeight = {'1x', 14};   % slightly taller label row
            stepCol.RowSpacing = 0; stepCol.Padding = [0 0 0 0];
            stepCol.BackgroundColor = COL.card;
            stepperArtists.dots(k) = uilabel(stepCol, 'Text', [char(9679) ' ' num2str(k)], ...
                'FontSize', 12, 'FontWeight','bold', 'HorizontalAlignment','center', 'FontColor', COL.grayNode);
            stepperArtists.labels(k) = uilabel(stepCol, 'Text', names{k}, 'FontSize', 8, ...
                'HorizontalAlignment','center', 'FontColor', COL.navySoft);
        end
    end

    function updateStepper(phaseIdx)
        n = numel(stepperArtists.dots);
        for k = 1:n
            if k < phaseIdx
                set(stepperArtists.dots(k), 'FontColor', COL.teal);
                set(stepperArtists.labels(k), 'FontColor', COL.navy, 'FontWeight','normal');
            elseif k == phaseIdx
                set(stepperArtists.dots(k), 'FontColor', COL.amber);
                set(stepperArtists.labels(k), 'FontColor', COL.amber, 'FontWeight','bold');
            else
                set(stepperArtists.dots(k), 'FontColor', COL.grayNode);
                set(stepperArtists.labels(k), 'FontColor', COL.navySoft, 'FontWeight','normal');
            end
        end
    end

    function cleanupAndClose()
        try, stop(playTimer); delete(playTimer); catch, end
        delete(fig);
    end
end

%% ================= UI HELPERS =================
function p = card(parent, COL)
    p = uipanel(parent, 'BackgroundColor',COL.card, 'BorderType','line', 'BorderColor',COL.cardEdge);
end

function [c, sld, valLbl] = designCard(parent, COL, name, unit, limits, val, ticks)
    c = card(parent, COL);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {15, 18, 34};
    g.RowSpacing = 2;
    g.BackgroundColor = COL.card;
    g.Padding = [6 3 6 3];
    uilabel(g, 'Text', name, 'FontSize',8.5, 'FontColor',COL.navySoft, 'FontWeight','bold');
    valLbl = uilabel(g, 'Text', sprintf('%d %s', val, unit), 'FontSize',14, 'FontWeight','bold', 'FontColor',COL.navy);
    sld = uislider(g, 'Limits',limits, 'Value',val, 'MajorTicks',ticks, 'FontColor',COL.navySoft, 'FontSize',7.5);
end

function [c, dd, noteLbl] = dropdownCard(parent, COL, name, items, defaultItem, defaultNote)
    c = card(parent, COL);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {14, 20, '1x'};
    g.RowSpacing = 2;
    g.BackgroundColor = COL.card;
    g.Padding = [6 3 6 3];
    uilabel(g, 'Text', name, 'FontSize',8.5, 'FontColor',COL.navySoft, 'FontWeight','bold');
    dd = uidropdown(g, 'Items',items, 'Value',defaultItem, 'FontSize',9.5, 'FontColor',COL.navy);
    noteLbl = uilabel(g, 'Text', defaultNote, 'FontSize',7, 'FontColor',COL.navySoft, 'WordWrap','on', 'VerticalAlignment','top');
end

function [c, valLbl] = kpiTile(parent, COL, name, unit, accent)
    c = uipanel(parent, 'BackgroundColor',COL.tile, 'BorderType','line', 'BorderColor',COL.tileEdge);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {2, '1x', 12};
    g.Padding = [3 1 3 1]; g.RowSpacing = 1; g.BackgroundColor = COL.tile;
    uipanel(g, 'BackgroundColor',accent, 'BorderType','none');
    valLbl = uilabel(g, 'Text','0', 'FontSize',16, 'FontWeight','bold', 'FontColor',COL.navy, 'HorizontalAlignment','center');
    uilabel(g, 'Text', [name ' (' unit ')'], 'FontSize',7, 'FontColor',COL.navySoft, 'HorizontalAlignment','center');
end

function [c, valLbl] = bmsTile(parent, COL, name, unit, accent)
    c = uipanel(parent, 'BackgroundColor',COL.tile, 'BorderType','line', 'BorderColor',COL.tileEdge);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {2, '1x', 12};
    g.Padding = [2 1 2 1]; g.RowSpacing = 1; g.BackgroundColor = COL.tile;
    uipanel(g, 'BackgroundColor',accent, 'BorderType','none');
    valLbl = uilabel(g, 'Text','0', 'FontSize',14, 'FontWeight','bold', 'FontColor',COL.navy, 'HorizontalAlignment','center');
    uilabel(g, 'Text', [name ' (' unit ')'], 'FontSize',6.5, 'FontColor',COL.navySoft, 'HorizontalAlignment','center');
end

function drawNode(ax, pos, label, accentColor, COL)
    x=pos(1); y=pos(2); w=pos(3); h=pos(4);
    rectangle(ax, 'Position',[x y w h], 'Curvature',0.12, 'FaceColor',[1 1 1], ...
        'EdgeColor',accentColor, 'LineWidth',1.8);
    text(ax, x+w/2, y+h/2, label, 'HorizontalAlignment','center', 'FontSize',6, ...
        'FontWeight','bold', 'Color',COL.navy);
end

function yline_(ax, yval, col, tm)
    if numel(tm) > 1, xr = [0 max(tm)]; else, xr = [0 1]; end
    plot(ax, xr, [yval yval], '--', 'Color',col, 'LineWidth',1.0);
end

function out = ternary(cond, a, b)
    if cond, out = a; else, out = b; end
end

%% ================= PHYSICS (identical to previous version) =================
function sw = enduranceSweep(eng_kW, radius_km, CFG, chem, motor, psoParams, payload, mtow, cruiseSpd)
    if nargin < 6, psoParams = []; end
    if nargin < 7, payload = 200; end
    if nargin < 8, mtow = 1000; end
    if nargin < 9, cruiseSpd = 250; end
    sw.batt = linspace(8, 50, CFG.sweep_points);
    sw.hr = zeros(1,CFG.sweep_points); sw.quiet = zeros(1,CFG.sweep_points); sw.feasible = zeros(1,CFG.sweep_points);
    for k = 1:CFG.sweep_points
        s = precomputeMission(eng_kW, sw.batt(k), radius_km, CFG.sweep_dt, CFG, [], [], [], ...
            chem, motor, psoParams, payload, mtow, cruiseSpd);
        sw.hr(k) = s.total_hr; sw.quiet(k) = s.quiet_min; sw.feasible(k) = s.feasible;
    end
end

function rtb = checkMotorOutRTB(simData, motorCfg)
    loiterIdx = find(simData.phaseIdx == 4, 1, 'last');
    if isempty(loiterIdx)
        rtb.pass = false; rtb.SoC_at_failure = simData.SoC(end); return;
    end
    fuel_at_point = simData.fuel(loiterIdx);
    SoC_at_point  = simData.SoC(loiterIdx);
    rtb.SoC_at_failure = SoC_at_point;
    r = simData.rtb; dt = 5;
    t_cruise_leg = (r.radius_km/r.cruise_speed_kmh)*3600;
    isaSigmaLocal = @(h) ((288.15 - 0.0065*h)/288.15) ^ (9.80665/(287.05*0.0065) - 1);
    eng_kW_cruise  = r.eng_kW * isaSigmaLocal(r.alt_cruise_m);
    eng_kW_landing = r.eng_kW * isaSigmaLocal(r.alt_cruise_m/2);
    cap_cruise  = motorCfg.out_frac * eng_kW_cruise;
    cap_landing = motorCfg.out_frac * eng_kW_landing;
    fuel_kg = fuel_at_point; batt_rem = SoC_at_point * r.batt_kWh;
    phases = {r.P_cruise, cap_cruise, t_cruise_leg; r.P_landing, cap_landing, r.t_landing};
    for pp = 1:2
        P_demand = phases{pp,1}; P_cap = phases{pp,2}; dur = phases{pp,3};
        if P_demand <= P_cap, P_eng = P_demand; P_batt = 0;
        else, P_eng = P_cap; P_batt = P_demand - P_cap; end
        n_steps = round(dur/dt);
        for k = 1:n_steps
            fuel_kg = fuel_kg - (P_eng*dt/3600)*r.SFC;
            if P_batt >= 0, bc = -(P_batt*dt/3600)/r.elec_eff; else, bc = 0; end
            raw = batt_rem + bc;
            if raw < r.SoC_min*r.batt_kWh - 1e-6, rtb.pass = false; return; end
            batt_rem = min(max(raw, r.SoC_min*r.batt_kWh), r.batt_kWh);
            if fuel_kg <= -2, rtb.pass = false; return; end
        end
    end
    rtb.pass = true;
end

function base = thermalBaseline(radius_km, P, M)
    base.eng_kW = P.climb;
    base.engine_mass_kg = base.eng_kW * M.specific_engine_mass;
    fixed = M.payload + M.airframe + M.avionics;
    base.fuel_kg = M.MTOW - fixed - base.engine_mass_kg;
    t_leg = (radius_km/P.cruise_speed_kmh)*3600;
    effSFC = @(P_demand) M.SFC * (1 + 0.30*max(0, 1 - min(1, P_demand/base.eng_kW)));
    P_takeoff_eff = min(P.takeoff, base.eng_kW);
    fuel_phases = P_takeoff_eff*P.t_takeoff/3600 * effSFC(P_takeoff_eff) + ...
                  P.climb*P.t_climb/3600 * effSFC(P.climb) + ...
                  2*P.cruise*t_leg/3600 * effSFC(P.cruise) + ...
                  P.landing*P.t_landing/3600 * effSFC(P.landing);
    base.loiter_hr = max(0, (base.fuel_kg - fuel_phases)/(P.loiter*effSFC(P.loiter)));
    base.hr = base.loiter_hr + (P.t_takeoff + P.t_climb + 2*t_leg + P.t_landing)/3600;
end

function simData = precomputeMission(eng_kW, batt_kWh, radius_km, dt, CFG, headwind_kmh, tailwind_kmh, alt_cruise_m, chosenChem, chosenMotor, psoParams, payload_kg, mtow_kg, cruise_speed_kmh)
    if nargin < 4 || isempty(dt), dt = 10; end
    if nargin < 5, CFG.fix_charge_fuel = true; end
    if nargin < 6 || isempty(headwind_kmh), headwind_kmh = 0; end
    if nargin < 7 || isempty(tailwind_kmh), tailwind_kmh = 0; end
    if nargin < 8 || isempty(alt_cruise_m), alt_cruise_m = 5000; end
    if nargin < 9 || isempty(chosenChem)
        chosenChem = struct('name','Li-ion NMC (flight-ready)', 'specE',150, 'Ccont',3.0, 'Cpeak',5.0);
    end
    if nargin < 10 || isempty(chosenMotor)
        chosenMotor = struct('name','Single motor (Max Endurance)', 'count',1, 'mass_kg',25.0, 'out_frac',0);
    end
    if nargin < 11 || isempty(psoParams)
        psoParams = struct('low',[0 0 30 60], 'med',[25 50 75], 'high',[40 70 100 100], ...
                           'outCharge',[0 50 100], 'outNeutral',[-20 0 20], 'outDischarge',[-100 -50 0]);
    end
    if nargin < 12 || isempty(payload_kg), payload_kg = 200; end
    if nargin < 13 || isempty(mtow_kg), mtow_kg = 1000; end
    if nargin < 14 || isempty(cruise_speed_kmh), cruise_speed_kmh = 250; end

    M.MTOW = mtow_kg; M.payload = payload_kg; M.airframe = 350; M.avionics = 75;
    M.generator = 30; M.motor = chosenMotor.mass_kg;
    M.specific_engine_mass = 0.8;
    M.battery_specific_energy = chosenChem.specE;
    M.SFC = 0.35; M.LHV_MJkg = 43.5;
    elec_eff = 0.92;
    SoC_min = 0.20; SoC_max = 1.00; SoC_init = 1.00;
    aux_kW = CFG.aux_power_kW;

    Aero.S=10; Aero.AR=14; Aero.e=0.8; Aero.CD0=0.025; Aero.eta_prop=0.80;
    aeroRhoSL = 1.225;
    aeroSigma = @(hh) ((288.15-0.0065*hh)/288.15)^(9.80665/(287.05*0.0065)-1);
    aeroRho   = @(hh) aeroRhoSL*aeroSigma(hh);
    Paero_kW  = @(V,hh) local_power_required(V, aeroRho(hh), M.MTOW*9.81, Aero.S, Aero.AR, Aero.e, Aero.CD0, Aero.eta_prop);

    h_climb_avg   = alt_cruise_m/2;
    h_loiter_alt  = max(alt_cruise_m - 1000, 500);
    h_landing_avg = alt_cruise_m/2;
    V_cruise_ms = cruise_speed_kmh / 3.6;
    V_climb_ms = 41.67; V_loiter_ms = 43.00; V_landing_ms = 40.00; ROC_ms = 5;

    P.takeoff = 120;
    P.climb   = Paero_kW(V_climb_ms, h_climb_avg) + (M.MTOW*9.81*ROC_ms/1000)/Aero.eta_prop;
    P.cruise  = Paero_kW(V_cruise_ms, alt_cruise_m);
    P.loiter  = Paero_kW(V_loiter_ms, h_loiter_alt);
    P.landing = Paero_kW(V_landing_ms, h_landing_avg);

    isaSigma = @(h) ((288.15 - 0.0065*h)/288.15) ^ (9.80665/(287.05*0.0065) - 1);
    engAvail = @(h) eng_kW * isaSigma(h);

    eng_kW_takeoff = engAvail(0);
    eng_kW_climb   = engAvail(h_climb_avg);
    eng_kW_cruise  = engAvail(alt_cruise_m);
    eng_kW_landing = engAvail(h_landing_avg);
    V_climb_kmh = 41.7*3.6; V_takeoff_kmh = 40.6*3.6; V_loiter = 43.0*3.6; V_landing = 40.0*3.6;
    ROC = 5; h_cruise = alt_cruise_m;
    P.t_climb = h_cruise/ROC; P.t_takeoff = 15; P.t_landing = 5*60;
    P.cruise_speed_kmh = cruise_speed_kmh;
    t_climb = P.t_climb; t_takeoff = P.t_takeoff; t_landing = P.t_landing;

    engine_mass_kg  = eng_kW * M.specific_engine_mass;
    battery_mass_kg = (batt_kWh*1000) / M.battery_specific_energy;
    fixed_mass = M.payload + M.airframe + M.avionics + M.generator + M.motor;
    fuel_mass_kg = M.MTOW - fixed_mass - engine_mass_kg - battery_mass_kg;

    B.cell_Wh = 18.5; B.cell_Ah = 5.0; B.cell_R = 0.015; B.nS = 112;
    B.V_cell_min = 3.00; B.V_cell_max = 4.20;
    nCellsTotal = max(B.nS, round(batt_kWh*1000/B.cell_Wh));
    B.nP = max(1, round(nCellsTotal/B.nS));
    B.Ah_pack = B.nP * B.cell_Ah;
    B.R_pack  = B.cell_R * B.nS / B.nP;
    B.V_nom   = B.nS * 3.70;
    B.mass_kg = battery_mass_kg;
    B.C_cont_max = chosenChem.Ccont; B.C_peak_max = chosenChem.Cpeak;
    B.T_amb_ground_C = 30; B.T_warn_C = 45; B.T_alarm_C = 55; B.T_lowWarn_C = 5;
    B.cp_J_kgK = 1000; B.hA_kW_K = 0.004 * max(battery_mass_kg,1);
    B.heat_frac = 0.60; B.EFC_EOL = 1000; B.fade_EOL = 0.20;
    B.V_pack_min = B.nS * B.V_cell_min;

    if fuel_mass_kg <= 5
        simData = blankSim(B, max(fuel_mass_kg,0), batt_kWh, SoC_init);
        simData.failReason = sprintf('INFEASIBLE – mass budget closed (only %.1f kg fuel left).', fuel_mass_kg);
        simData.baseline = thermalBaseline(radius_km, P, M);
        return;
    end

    groundspeed_out  = max(10, cruise_speed_kmh - headwind_kmh);
    groundspeed_back = cruise_speed_kmh + tailwind_kmh;
    t_cruise_out  = (radius_km/groundspeed_out)*3600;
    t_cruise_back = (radius_km/groundspeed_back)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init;
    battery_kWh_remaining = SoC*batt_kWh;

    if P.cruise <= eng_kW_cruise
        P_cruise_eng = P.cruise; P_sur_cruise = (eng_kW_cruise - P.cruise)*0.5;
    else
        P_cruise_eng = eng_kW_cruise; P_sur_cruise = 0;
    end
    if ~CFG.fix_charge_fuel, P_sur_cruise = 0; end
    P_landing_eng = min(P.landing, eng_kW_landing);
    total_reserve = ((P_cruise_eng + P_sur_cruise)*(t_cruise_back/3600))*M.SFC ...
                  + (P_landing_eng*(t_landing/3600))*M.SFC;

    QUIET_PERIOD = 3600; QUIET_DUR = 600; QUIET_MIN_SOC = 0.35;

    T=[]; R=[]; C=[]; A=[]; AS=[]; PE=[]; PB=[]; SC=[]; FL=[]; EP=[]; MP=[]; EF=[]; PH=[]; PHN={};
    FR=[]; DEM=[]; CR=[]; PV=[]; PI=[]; PT=[]; AT=[]; SH=[]; EC=[];

    T_pack = B.T_amb_ground_C; fade = 0; EFC = 0; Ah_thru = 0;
    peakC = 0; peakT = -99; minT = 99; minSoC = SoC_init; minV = 1e9;
    t_total = 0; quiet_time = 0; feasible = 1; range_so_far = 0; failReason = '';

    function ok = logStep(P_eng_shaft, P_batt_out, P_sur, alt_now, P_demand, phIdx, phName, rangeNow, crossNow, forceHonest)
        if nargin < 10, forceHonest = false; end
        ok = 1;
        if CFG.fix_charge_fuel || forceHonest
            P_eng_fuel = P_eng_shaft + P_sur;
        else
            P_eng_fuel = P_eng_shaft;
        end
        fuel_kg = fuel_kg - (P_eng_fuel*dt/3600)*M.SFC;
        bc = -(P_batt_out*dt/3600)/elec_eff + (P_sur*dt/3600)*elec_eff - (aux_kW*dt/3600)/elec_eff;
        raw = battery_kWh_remaining + bc;
        if raw < SoC_min*batt_kWh - 1e-6
            feasible = 0;
            failReason = 'INFEASIBLE – battery reached 20% SoC floor (incl. external systems).';
            ok = 0; return;
        end
        battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
        SoC = battery_kWh_remaining/batt_kWh;
        if fuel_kg <= -2
            feasible = 0; failReason = 'INFEASIBLE – fuel exhausted.'; ok = 0; return;
        end

        P_b_net = P_batt_out - P_sur + aux_kW;
        V_oc = B.nS * (3.30 + 0.90*SoC);
        I_pack = P_b_net*1000 / max(V_oc,1);
        V_term = V_oc - I_pack*B.R_pack;
        C_rate = abs(I_pack)/B.Ah_pack;

        T_amb = B.T_amb_ground_C - 6.5*(alt_now/1000);
        Q_kW = abs(P_b_net)*(1-elec_eff)*B.heat_frac;
        T_pack = T_pack + (Q_kW - B.hA_kW_K*(T_pack - T_amb)) / (B.mass_kg*B.cp_J_kgK/1000) * dt;

        dEFC = abs(P_b_net)*dt/3600 / (2*batt_kWh);
        kT = 2^((T_pack - 25)/10); kC = 1 + 0.25*max(0, C_rate - 1);
        fade = fade + (B.fade_EOL/B.EFC_EOL)*dEFC*kT*kC;
        EFC = EFC + dEFC; Ah_thru = Ah_thru + abs(I_pack)*dt/3600;

        peakC = max(peakC, C_rate); peakT = max(peakT, T_pack); minT = min(minT, T_pack);
        minSoC = min(minSoC, SoC); minV = min(minV, V_term);

        P_fuel_chem = (P_eng_fuel*M.SFC) * M.LHV_MJkg*1000/3600;
        eta = 100 * (P_demand + aux_kW) / max(P_fuel_chem + max(P_b_net,0), 1e-6);

        t_total = t_total + dt;
        T(end+1)=t_total; R(end+1)=rangeNow; C(end+1)=crossNow; A(end+1)=alt_now;
        AS(end+1)=phaseSpeed(phIdx); PE(end+1)=P_eng_fuel; PB(end+1)=P_b_net - aux_kW;
        SC(end+1)=SoC; FL(end+1)=fuel_kg; DEM(end+1)=P_demand;
        EP(end+1)=100*P_eng_fuel/max(engAvail(alt_now),eps); MP(end+1)=P_demand;
        EF(end+1)=eta; FR(end+1)=P_eng_fuel*M.SFC;
        PH(end+1)=phIdx; PHN{end+1}=phName;
        CR(end+1)=C_rate; PV(end+1)=V_term; PI(end+1)=I_pack;
        PT(end+1)=T_pack; AT(end+1)=T_amb; SH(end+1)=100*(1-fade); EC(end+1)=EFC;
    end

    function v = phaseSpeed(ph)
        switch ph
            case 1, v = V_takeoff_kmh; case 2, v = V_climb_kmh;
            case 3, v = cruise_speed_kmh; case 4, v = V_loiter; otherwise, v = V_landing;
        end
    end

    P_eng = min(P.takeoff, eng_kW_takeoff); P_batt = max(0, P.takeoff-eng_kW_takeoff);
    for k = 1:max(round(t_takeoff/dt),1)
        if ~logStep(P_eng, P_batt, 0, 0, P.takeoff, 1, 'Takeoff', range_so_far, 0), break; end
    end

    if feasible
        if P.climb <= eng_kW_climb, P_eng = P.climb; P_batt = 0;
        else, P_eng = eng_kW_climb; P_batt = P.climb - eng_kW_climb; end
        n = round(t_climb/dt);
        for k = 1:n
            range_so_far = range_so_far + (V_climb_kmh/3600)*dt;
            if ~logStep(P_eng, P_batt, 0, h_cruise*(k/n), P.climb, 2, 'Climb', range_so_far, 0), break; end
        end
    end

    if feasible
        [P_eng, P_batt, P_sur] = cruiseSplit(P.cruise, eng_kW_cruise, CFG);
        n = round(t_cruise_out/dt);
        for k = 1:n
            range_so_far = range_so_far + (groundspeed_out/3600)*dt;
            if ~logStep(P_eng, P_batt, P_sur, h_cruise, P.cruise, 3, 'Cruise-Out', range_so_far, 0), break; end
        end
    end

    quiet_min_total = 0;
    if feasible
        spare_kW = eng_kW_cruise - P.loiter;
        loiter_start = t_total; last_slot = -1; allow_win = false;
        theta = 0; loiter_r_km = max(1, radius_km*0.02);
        base_range = range_so_far; guard = 0;
        while fuel_kg > total_reserve && feasible && guard < 40000
            guard = guard + 1;
            tin = t_total - loiter_start;
            slot = floor(tin/QUIET_PERIOD);
            due = mod(tin, QUIET_PERIOD) < QUIET_DUR;
            if slot ~= last_slot, last_slot = slot; allow_win = (SoC > QUIET_MIN_SOC); end
            if due && allow_win
                P_eng = 0; P_batt = P.loiter; P_sur = 0; quiet_time = quiet_time + dt;
            elseif spare_kW < 0
                P_eng = eng_kW_cruise; P_batt = P.loiter - eng_kW_cruise; P_sur = 0;
            else
                act = fuzzy_ems(SoC*100, psoParams);
                if act >= 0
                    P_ch = (act/100)*spare_kW; P_eng = P.loiter; P_batt = 0; P_sur = P_ch;
                else
                    df = -act/100; P_bd = df*P.loiter; P_eng = P.loiter - P_bd; P_batt = P_bd; P_sur = 0;
                end
            end
            theta = theta + 0.05;
            logStep(P_eng, P_batt, P_sur, h_loiter_alt, P.loiter, 4, 'Loiter', ...
                base_range + loiter_r_km*cos(theta), loiter_r_km*sin(theta), true);
        end
        quiet_min_total = quiet_time/60; range_so_far = base_range;
    end

    if feasible
        [P_eng, P_batt, P_sur] = cruiseSplit(P.cruise, eng_kW_cruise, CFG);
        n = round(t_cruise_back/dt);
        for k = 1:n
            range_so_far = max(0, range_so_far - (groundspeed_back/3600)*dt);
            if ~logStep(P_eng, P_batt, P_sur, h_cruise, P.cruise, 3, 'Cruise-Back', range_so_far, 0), break; end
        end
    end

    if feasible
        P_eng = min(P.landing, eng_kW_landing); P_batt = max(0, P.landing-eng_kW_landing);
        n = round(t_landing/dt);
        for k = 1:n
            range_so_far = max(0, range_so_far - (V_landing/3600)*dt);
            if ~logStep(P_eng, P_batt, 0, max(0,h_cruise*(1-k/n)), P.landing, 5, 'Descent', range_so_far, 0), break; end
        end
    end

    if isempty(T)
        simData = blankSim(B, fuel_mass_kg, batt_kWh, SoC_init);
        simData.failReason = 'INFEASIBLE – failed on first time step.';
        simData.baseline = thermalBaseline(radius_km, P, M);
        return;
    end

    motor_rated_kW = max(1, max(MP) * 1.10);
    MPpct = 100 * MP / motor_rated_kW;

    P_b_prop  = max(PB, 0); P_th_chg = max(-PB, 0); P_th_prop = PE - P_th_chg;
    thermShare = 100 * P_th_prop ./ max(DEM, 1e-6);
    E_th_cum = cumsum(PE)*dt/3600; E_bo_cum = cumsum(P_b_prop)*dt/3600;
    E_bi_cum = cumsum(P_th_chg)*dt/3600; E_pr_cum = cumsum(DEM)*dt/3600;
    fuelUsed = fuel_mass_kg - FL;
    endur_h = T/3600; endurRate = endur_h ./ max(fuelUsed, 0.01);
    usable_now = max(FL - total_reserve, 0);
    FR_avg = fuelUsed ./ max(endur_h, 1e-6);
    endurProj = endur_h + usable_now ./ max(FR_avg, 0.1);

    reasons = {}; verdict = 'NOMINAL';
    if peakC > B.C_peak_max
        reasons{end+1} = sprintf('peak %.2f C exceeds %.1f C limit', peakC, B.C_peak_max); verdict = 'ALARM';
    elseif peakC > B.C_cont_max
        reasons{end+1} = sprintf('peak %.2f C above continuous %.1f C', peakC, B.C_cont_max); verdict = 'CAUTION';
    end
    if peakT > B.T_alarm_C
        reasons{end+1} = sprintf('pack %.1f °C', peakT); verdict = 'ALARM';
    elseif peakT > B.T_warn_C
        reasons{end+1} = sprintf('pack %.1f °C', peakT);
        if ~strcmp(verdict,'ALARM'), verdict = 'CAUTION'; end
    end
    if minT < B.T_lowWarn_C
        reasons{end+1} = sprintf('cold-soak %.1f °C', minT);
        if ~strcmp(verdict,'ALARM'), verdict = 'CAUTION'; end
    end
    if minV < B.V_pack_min
        reasons{end+1} = sprintf('voltage %.0f V below floor', minV); verdict = 'ALARM';
    end
    if isempty(reasons), bmsReason = 'All channels inside limits.';
    else, bmsReason = ['BMS: ' strjoin(reasons, '; ') '.']; end

    simData.t=T; simData.range=R; simData.cross=C; simData.alt=A; simData.airspeed=AS;
    simData.Peng=PE; simData.Pbatt=PB; simData.SoC=SC; simData.fuel=FL; simData.Pdem=DEM;
    simData.engPct=EP; simData.motorPct=MPpct; simData.eff=EF;
    simData.phaseIdx=PH; simData.phaseName=PHN;
    simData.fuelRate=FR; simData.fuelUsed=fuelUsed;
    simData.fuel0=fuel_mass_kg; simData.reserve_kg=total_reserve; simData.fuel_used_tot=fuelUsed(end);
    simData.P_th_prop=P_th_prop; simData.P_b_prop=P_b_prop; simData.P_th_chg=P_th_chg;
    simData.thermShare=thermShare;
    simData.E_th_cum=E_th_cum; simData.E_bo_cum=E_bo_cum; simData.E_bi_cum=E_bi_cum; simData.E_pr_cum=E_pr_cum;
    simData.thermShare_tot = 100*(E_pr_cum(end) - E_bo_cum(end))/max(E_pr_cum(end),eps);
    simData.C_rate=CR; simData.packV=PV; simData.packI=PI;
    simData.packT=PT; simData.ambT=AT; simData.SoH=SH; simData.EFC=EC;
    simData.BMS=B; simData.bmsVerdict=verdict; simData.bmsReason=bmsReason;
    simData.peakC=peakC; simData.peakT=peakT; simData.minT=minT;
    simData.minSoC=minSoC; simData.minV=minV;
    simData.SoH_end=SH(end); simData.Ah_thru=Ah_thru; simData.EFC_total=EFC;
    simData.sorties_to_EOL = B.fade_EOL / max(1-SH(end)/100, 1e-12);
    simData.DoD = 100*(SoC_init - minSoC);
    simData.endurRate=endurRate; simData.endurProj=endurProj;
    simData.feasible=feasible; simData.total_hr=T(end)/3600; simData.quiet_min=quiet_min_total;
    simData.motor_rated_kW=motor_rated_kW;
    if feasible, simData.failReason = ''; else, simData.failReason = failReason; end
    simData.baseline = thermalBaseline(radius_km, P, M);
    endurance_cost = max(simData.baseline.hr - simData.total_hr, 1e-6);
    simData.quiet_per_hr_traded = quiet_min_total / endurance_cost;
    simData.rtb.eng_kW = eng_kW; simData.rtb.batt_kWh = batt_kWh;
    simData.rtb.radius_km = radius_km; simData.rtb.SFC = M.SFC;
    simData.rtb.elec_eff = elec_eff; simData.rtb.SoC_min = SoC_min;
    simData.rtb.P_cruise = P.cruise; simData.rtb.P_landing = P.landing;
    simData.rtb.t_landing = t_landing; simData.rtb.cruise_speed_kmh = cruise_speed_kmh;
    simData.rtb.alt_cruise_m = alt_cruise_m;
end

function [P_eng, P_batt, P_sur] = cruiseSplit(P_cruise, eng_kW, CFG)
    if P_cruise <= eng_kW
        P_eng = P_cruise; P_batt = 0; P_sur = (eng_kW - P_cruise)*0.5;
    else
        P_eng = eng_kW; P_batt = P_cruise - eng_kW; P_sur = 0;
    end
end

function s = blankSim(B, fuel0, batt_kWh, SoC_init)
    z = 0;
    s.t=z; s.range=z; s.cross=z; s.alt=z; s.airspeed=z;
    s.Peng=z; s.Pbatt=z; s.SoC=SoC_init; s.fuel=fuel0; s.Pdem=z;
    s.engPct=z; s.motorPct=z; s.eff=z; s.phaseIdx=1; s.phaseName={'Infeasible'};
    s.fuelRate=z; s.fuelUsed=z; s.fuel0=max(fuel0,eps); s.reserve_kg=z; s.fuel_used_tot=z;
    s.P_th_prop=z; s.P_b_prop=z; s.P_th_chg=z; s.thermShare=z;
    s.E_th_cum=z; s.E_bo_cum=z; s.E_bi_cum=z; s.E_pr_cum=z; s.thermShare_tot=z;
    s.C_rate=z; s.packV=B.V_nom; s.packI=z; s.packT=B.T_amb_ground_C;
    s.ambT=B.T_amb_ground_C; s.SoH=100; s.EFC=z;
    s.BMS=B; s.bmsVerdict='NO DATA'; s.bmsReason='Mission did not start.';
    s.peakC=z; s.peakT=B.T_amb_ground_C; s.minT=B.T_amb_ground_C;
    s.minSoC=SoC_init; s.minV=B.V_nom; s.SoH_end=100; s.Ah_thru=z; s.EFC_total=z;
    s.sorties_to_EOL=Inf; s.DoD=z; s.endurRate=z; s.endurProj=z;
    s.feasible=0; s.total_hr=z; s.quiet_min=z; s.motor_rated_kW=z;
    s.quiet_per_hr_traded=z; s.failReason='INFEASIBLE.';
end

function battery_action = fuzzy_ems(SoC_pct, psoParams)
    if nargin < 2 || isempty(psoParams)
        psoParams = struct('low',[0 0 30 60], 'med',[25 50 75], 'high',[40 70 100 100], ...
                           'outCharge',[0 50 100], 'outNeutral',[-20 0 20], 'outDischarge',[-100 -50 0]);
    end
    persistent SoCgrid LUT lastParams
    if isempty(LUT) || ~isequal(lastParams, psoParams)
        SoCgrid = 0:0.5:100; LUT = zeros(size(SoCgrid));
        for ii = 1:numel(SoCgrid), LUT(ii) = fuzzy_ems_core(SoCgrid(ii), psoParams); end
        lastParams = psoParams;
    end
    battery_action = interp1(SoCgrid, LUT, min(100, max(0, SoC_pct)), 'linear');
end

function battery_action = fuzzy_ems_core(SoC_pct, p)
    muLow  = trapmf(SoC_pct, p.low);
    muMed  = trimf(SoC_pct,  p.med);
    muHigh = trapmf(SoC_pct, p.high);
    x = linspace(-100,100,401);
    outCharge = trimf(x, p.outCharge); outNeutral = trimf(x, p.outNeutral); outDischarge = trimf(x, p.outDischarge);
    agg = max(min(muLow,outCharge), max(min(muMed,outNeutral), min(muHigh,outDischarge)));
    if sum(agg)==0, battery_action = 0; else, battery_action = sum(x.*agg)/sum(agg); end
end

function y = trapmf(x, p)
    a=p(1); b=p(2); c=p(3); d=p(4);
    y = max(min(min((x-a)/max(b-a,eps), 1), (d-x)/max(d-c,eps)), 0);
end

function y = trimf(x, p)
    a=p(1); b=p(2); c=p(3);
    y = max(min((x-a)/max(b-a,eps), (c-x)/max(c-b,eps)), 0);
end

function P_shaft_kW = local_power_required(V_ms, rho, W_N, S, AR, e, CD0, eta_prop)
    q = 0.5*rho*V_ms^2; CL = W_N/(q*S); CD = CD0 + CL^2/(pi*e*AR);
    D = CD*q*S; P_aero = D*V_ms; P_shaft_kW = (P_aero/eta_prop)/1000;
end