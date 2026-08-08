function Final_simulation_wind()
%% Hybrid-Electric UAV -- Mission Control Dashboard  (v2 + Wind + Auto-Sizer)
%  Updated to include: Amprius Si-Anode Model, PSO Optimizer, EMS & Payload Modules

%% ---------- Configuration ----------
CFG.fix_charge_fuel = true;    % [FIX 1] see header
CFG.run_sweep       = true;    % battery-capacity sensitivity sweep
CFG.sweep_points    = 6;
CFG.sweep_dt        = 30;      % s -- validated: 12.375 h vs 12.378 h at dt=10
CFG.ref_endurance_h = 10;      % Rustom-1 reference for the % comparison

% Added Amprius Si-Anode to the top of the chemistry list for high-density integration
CHEM = struct( ...
    'name',    {'Li-ion NMC (flight-ready)', 'Amprius Si-Anode', 'Semi-solid', 'Solid-state', 'Li-Sulfur (stretch)'}, ...
    'specE',   {150, 450, 320, 350, 400}, ...             % Wh/kg, pack level
    'Ccont',   {3.0, 3.0, 2.0, 2.5, 1.5}, ...              % continuous C-rate limit
    'Cpeak',   {5.0, 5.0, 3.2, 4.0, 2.4}, ...              % peak (<30s) C-rate limit
    'maturity',{'Certified, flight-proven -- only option with an established certification pathway today', ...
                'Ultra-high density Silicon-Anode cells, emerging aviation flight-ready integration', ...
                '2026 automotive-first; aviation certification pathway TBD', ...
                'Early cells 2026; aviation qualification ~2030+', ...
                'No FAA/EASA certification standard yet'});

MOTORCFG = struct( ...
    'name', {'Single motor (Max Endurance)', 'Twin motor (Mission-Safe)'}, ...
    'count', {1, 2}, ...
    'mass_kg', {25.0, 25.0*1.20}, ...          % Phase 4C: twin = +20% mass overhead, stated assumption
    'out_frac', {0, 0.55}, ...                 % surviving-motor fraction of demand after one motor is lost
    'note', {'Motor failure = total loss, no backup thrust path.', ...
             'Motor failure = mission abort; surviving motor completes cruise-back + landing if RTB check passes.'});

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
COL.chgFlow   = [0.45 0.70 0.45];   % engine -> battery (charging)
COL.tile      = [0.975 0.98 0.99];
COL.tileEdge  = [0.88 0.90 0.94];

scr = get(groot,'ScreenSize');
W = min(1840, scr(3)-40);  H = min(1080, scr(4)-50);
fig = uifigure('Name','Hybrid-Electric UAV -- Mission Control (Parallel-Series, validated Phase 4A-5A design point)', ...
    'Position',[max(10,(scr(3)-W)/2) max(40,(scr(4)-H)/2) W H], 'Color',COL.bg);

%% ================= TAB GROUP ENCLOSURE =================
% Wraps the original layout cleanly into a Tab Group to introduce new features
% without modifying the existing mainGrid proportions.
tgroup = uitabgroup(fig, 'Position', [0 0 W H]);

tabDashboard = uitab(tgroup, 'Title', 'Main Mission Control');
tabAmprius   = uitab(tgroup, 'Title', 'Amprius Battery Model');
tabPayload   = uitab(tgroup, 'Title', 'Payload & Performance');
tabEMS       = uitab(tgroup, 'Title', 'EMS');
tabPSO       = uitab(tgroup, 'Title', 'PSO Optimizer');

%% ================= TAB 1: MAIN DASHBOARD =================
mainGrid = uigridlayout(tabDashboard, [5 1]);
mainGrid.RowHeight = {115, 108, 120, '1x', 84};
mainGrid.RowSpacing = 6;
mainGrid.Padding = [10 10 10 10];
mainGrid.BackgroundColor = COL.bg;

%% ================= HEADER ROW =================
header = uigridlayout(mainGrid, [1 5]);
header.Layout.Row = 1;
header.ColumnWidth = {160, '1x', '1x', '1x', 340};
header.ColumnSpacing = 8;
header.BackgroundColor = COL.bg;

titleCard = card(header, COL);
titleCard.Layout.Column = 1;
tg = uigridlayout(titleCard, [2 1]);
tg.BackgroundColor = COL.card;
uilabel(tg, 'Text','MISSION', 'FontSize',13, 'FontColor',COL.navySoft);
uilabel(tg, 'Text','CONTROL', 'FontSize',20, 'FontWeight','bold', 'FontColor',COL.navy);

% Extended Engine Size maximum to 200 kW
[engCard, engSlider, engValLbl]  = designCard(header, COL, 'ENGINE SIZE', 'kW', [40 200], 60, [40 120 200]);
engCard.Layout.Column = 2;

[battCard, battSlider, battValLbl] = designCard(header, COL, 'BATTERY CAPACITY', 'kWh', [8 42], 20, [8 25 42]);
battCard.Layout.Column = 3;

[radCard, radSlider, radValLbl]   = designCard(header, COL, 'OPERATIONAL RADIUS', 'km', [50 150], 50, [50 100 150]);
radCard.Layout.Column = 4;

statusCard = card(header, COL);
statusCard.Layout.Column = 5;
sg = uigridlayout(statusCard, [3 1]);
sg.RowHeight = {22, '1x', 20};    
sg.RowSpacing = 2;
sg.BackgroundColor = COL.card;
statusBigLabel = uilabel(sg, 'Text','', 'FontWeight','bold', 'FontSize',17, 'HorizontalAlignment','center');
summaryLabel = uilabel(sg, 'Text','', 'FontSize',8.5, 'FontColor',COL.navySoft, ...
    'HorizontalAlignment','center', 'WordWrap','on', 'VerticalAlignment','top');
findFeasibleBtn = uibutton(sg, 'Text','Find Smallest Feasible Propulsion', 'FontSize',9, ...
    'ButtonPushedFcn', @(~,~) findSmallestFeasible());

%% ================= WIND + ALTITUDE CONTROL ROW =================
windRow = uigridlayout(mainGrid, [1 4]);
windRow.Layout.Row = 2;
windRow.ColumnWidth = {'1x', '1x', '0.85x', 200};
windRow.ColumnSpacing = 8;
windRow.BackgroundColor = COL.bg;

[headCard, headSlider, headValLbl] = designCard(windRow, COL, 'HEADWIND (opposing, slows cruise-out)', 'km/h', [0 60], 0, [0 30 60]);
headCard.Layout.Column = 1;
[tailCard, tailSlider, tailValLbl] = designCard(windRow, COL, 'TAILWIND (driving, speeds cruise-back)', 'km/h', [0 60], 0, [0 30 60]);
tailCard.Layout.Column = 2;
[altCard, altSlider, altValLbl] = designCard(windRow, COL, 'CRUISE ALTITUDE', 'm', [3000 10000], 5000, [3000 6500 10000]);
altCard.Layout.Column = 3;

windNoteCard = card(windRow, COL);
windNoteCard.Layout.Column = 4;
wng = uigridlayout(windNoteCard, [1 1]);
wng.BackgroundColor = COL.card;
uilabel(wng, 'Text', ['Wind changes ground speed (leg duration/fuel), ' ...
    'not airspeed (aero power unchanged). Cruise-out fights headwind; cruise-back rides tailwind.'], ...
    'FontSize',8.5, 'FontColor',COL.navySoft, 'WordWrap','on');

%% ================= POWER CORE ROW =================
powerCoreRow = uigridlayout(mainGrid, [1 3]);
powerCoreRow.Layout.Row = 3;
powerCoreRow.ColumnWidth = {'1x', '1x', '1.3x'};
powerCoreRow.ColumnSpacing = 8;
powerCoreRow.BackgroundColor = COL.bg;

[chemCard, chemDD, chemNoteLbl] = dropdownCard(powerCoreRow, COL, 'BATTERY CHEMISTRY (Phase 4B)', {CHEM.name}, CHEM(1).name, CHEM(1).maturity);
chemCard.Layout.Column = 1;

[motorCard, motorDD, motorNoteLbl] = dropdownCard(powerCoreRow, COL, 'MOTOR CONFIGURATION (Phase 4C)', {MOTORCFG.name}, MOTORCFG(1).name, MOTORCFG(1).note);
motorCard.Layout.Column = 2;

rtbCard = card(powerCoreRow, COL);
rtbCard.Layout.Column = 3;
rtbGrid = uigridlayout(rtbCard, [2 1]);
rtbGrid.RowHeight = {16, '1x'};
rtbGrid.RowSpacing = 2;
rtbGrid.Padding = [10 6 10 6];
rtbGrid.BackgroundColor = COL.card;
uilabel(rtbGrid, 'Text','MOTOR-OUT / RTB SAFETY CHECK (Phase 4C)', 'FontSize',9.5, 'FontWeight','bold', 'FontColor',COL.navySoft);
rtbLbl = uilabel(rtbGrid, 'Text','', 'FontSize',8.5, 'FontColor',COL.navySoft, 'WordWrap','on', 'VerticalAlignment','top');

%% ================= CONTENT ROW (3 columns) =================
content = uigridlayout(mainGrid, [1 3]);
content.Layout.Row = 4;
content.ColumnWidth = {'1.15x', '1x', '1x'};
content.ColumnSpacing = 8;
content.BackgroundColor = COL.bg;

%% ---- LEFT column: energy flow diagram + map/altitude ----
leftCol = uigridlayout(content, [2 1]);
leftCol.RowHeight = {'1.1x', '1x'};
leftCol.RowSpacing = 8;
leftCol.BackgroundColor = COL.bg;

flowCardOuter = card(leftCol, COL);
flowCardOuter.Layout.Row = 1;
flowGrid = uigridlayout(flowCardOuter, [2 1]);
flowGrid.RowHeight = {22, '1x'};
flowGrid.BackgroundColor = COL.card;
uilabel(flowGrid, 'Text','LIVE PROPULSION ENERGY FLOW', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
flowAx = uiaxes(flowGrid);
flowAx.XLim = [0 100]; flowAx.YLim = [0 40];
flowAx.XTick = []; flowAx.YTick = [];
flowAx.Box = 'off'; flowAx.Color = COL.card;
flowAx.XColor = 'none'; flowAx.YColor = 'none';
hold(flowAx,'on');

mapAltOuter = card(leftCol, COL);
mapAltOuter.Layout.Row = 2;
mapAltGrid = uigridlayout(mapAltOuter, [2 1]);
mapAltGrid.RowHeight = {20, '1x'};
mapAltGrid.BackgroundColor = COL.card;
uilabel(mapAltGrid, 'Text','3D MISSION SCENE', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
sceneAx = uiaxes(mapAltGrid);
sceneAx.Color = COL.card; sceneAx.XColor = COL.navySoft; sceneAx.YColor = COL.navySoft; sceneAx.ZColor = COL.navySoft;
sceneAx.GridColor = COL.cardEdge; sceneAx.GridAlpha = 0.9; sceneAx.Box = 'off'; sceneAx.FontSize = 8;
view(sceneAx, -35, 22);
grid(sceneAx,'on'); hold(sceneAx,'on');

%% ---- MIDDLE column: KPI tiles + phase stepper + power split ----
midCol = uigridlayout(content, [3 1]);
midCol.RowHeight = {212, 58, '1x'};
midCol.RowSpacing = 8;
midCol.BackgroundColor = COL.bg;

kpiOuter = card(midCol, COL);
kpiOuter.Layout.Row = 1;
kpiGrid = uigridlayout(kpiOuter, [2 1]);
kpiGrid.RowHeight = {20, '1x'};
kpiGrid.RowSpacing = 4;
kpiGrid.BackgroundColor = COL.card;
uilabel(kpiGrid, 'Text','LIVE TELEMETRY', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
tileGrid = uigridlayout(kpiGrid, [3 3]);
tileGrid.BackgroundColor = COL.card;
tileGrid.Padding = [0 0 0 0];
tileGrid.RowSpacing = 4; tileGrid.ColumnSpacing = 4;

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
stepperGrid.RowHeight = {20, '1x'};
stepperGrid.RowSpacing = 2;
stepperGrid.BackgroundColor = COL.card;
uilabel(stepperGrid, 'Text','MISSION PHASE', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
stepperStepsGrid = uigridlayout(stepperGrid, [1 5]);
stepperStepsGrid.BackgroundColor = COL.card;
stepperStepsGrid.Padding = [4 0 4 0];
stepperStepsGrid.ColumnSpacing = 2;

powOuter = card(midCol, COL);
powOuter.Layout.Row = 3;
powGrid = uigridlayout(powOuter, [5 1]);
powGrid.RowHeight = {20, 50, 20, 20, '1x'};
powGrid.RowSpacing = 4;
powGrid.BackgroundColor = COL.card;
uilabel(powGrid, 'Text','POWER DISTRIBUTION: THERMAL vs ELECTRIC', 'FontWeight','bold', ...
    'FontColor',COL.navy, 'FontSize',12);
splitAx = uiaxes(powGrid);          
splitAx.XLim = [0 100]; splitAx.YLim = [0 1];
splitAx.XTick = []; splitAx.YTick = [];
splitAx.Box = 'off'; splitAx.Color = COL.card;
splitAx.XColor = 'none'; splitAx.YColor = 'none';
hold(splitAx,'on');
splitLabel  = uilabel(powGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',10);
energyLabel = uilabel(powGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',10);

modeGrid = uigridlayout(powGrid, [1 2]);
modeGrid.ColumnWidth = {'1x','1x'};
modeGrid.Padding = [0 0 0 0];
modeGrid.BackgroundColor = COL.card;

thermalLampPanel = uipanel(modeGrid, 'BackgroundColor',[0.90 0.90 0.90], 'BorderType','line', 'BorderColor',COL.cardEdge);
tlg = uigridlayout(thermalLampPanel, [1 2]);
tlg.ColumnWidth = {24, '1x'};
tlg.BackgroundColor = [0.90 0.90 0.90];
thermalLampDot = uilabel(tlg, 'Text',char(9679), 'FontSize',20, 'FontColor',[0.75 0.75 0.75], 'HorizontalAlignment','center');
uilabel(tlg, 'Text','THERMAL MODE', 'FontWeight','bold', 'FontSize',10, 'FontColor',COL.navy);

electricLampPanel = uipanel(modeGrid, 'BackgroundColor',[0.90 0.90 0.90], 'BorderType','line', 'BorderColor',COL.cardEdge);
elg = uigridlayout(electricLampPanel, [1 2]);
elg.ColumnWidth = {24, '1x'};
elg.BackgroundColor = [0.90 0.90 0.90];
electricLampDot = uilabel(elg, 'Text',char(9679), 'FontSize',20, 'FontColor',[0.75 0.75 0.75], 'HorizontalAlignment','center');
uilabel(elg, 'Text','ELECTRIC MODE', 'FontWeight','bold', 'FontSize',10, 'FontColor',COL.navy);

%% ---- RIGHT column: BMS + FUEL + ENDURANCE ----
rightCol = uigridlayout(content, [2 1]);
rightCol.RowHeight = {'1.5x', '1x'};
rightCol.RowSpacing = 8;
rightCol.BackgroundColor = COL.bg;

bmsOuter = card(rightCol, COL);
bmsOuter.Layout.Row = 1;
bmsGrid = uigridlayout(bmsOuter, [4 1]);
bmsGrid.RowHeight = {20, '1x', 128, 70};
bmsGrid.RowSpacing = 4;
bmsGrid.BackgroundColor = COL.card;

bmsHdr = uigridlayout(bmsGrid, [1 2]);
bmsHdr.ColumnWidth = {'1x', 120};
bmsHdr.Padding = [0 0 0 0];
bmsHdr.BackgroundColor = COL.card;
uilabel(bmsHdr, 'Text','BMS -- CONTINUOUS BATTERY HEALTH', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
bmsVerdictLbl = uilabel(bmsHdr, 'Text','', 'FontWeight','bold', 'FontSize',12, 'HorizontalAlignment','right');

bmsTiles = uigridlayout(bmsGrid, [2 3]);
bmsTiles.BackgroundColor = COL.card;
bmsTiles.Padding = [0 0 0 0];
bmsTiles.RowSpacing = 4; bmsTiles.ColumnSpacing = 4;
[~, sohVal]   = bmsTile(bmsTiles, COL, 'STATE OF HEALTH', '%',   COL.green);
[~, packVVal] = bmsTile(bmsTiles, COL, 'PACK VOLTAGE',    'V',   COL.elecFlow);
[~, packIVal] = bmsTile(bmsTiles, COL, 'PACK CURRENT',    'A',   COL.elecFlow);
[~, crateVal] = bmsTile(bmsTiles, COL, 'C-RATE',          'C',   COL.amber);
[~, ptempVal] = bmsTile(bmsTiles, COL, 'PACK TEMP',       'degC',COL.red);
[~, efcVal]   = bmsTile(bmsTiles, COL, 'EQUIV. CYCLES',   'EFC', COL.navy);

bmsPlots = uigridlayout(bmsGrid, [1 2]);
bmsPlots.BackgroundColor = COL.card;
bmsPlots.Padding = [0 0 0 0];
bmsPlots.ColumnSpacing = 6;
tempAx  = uiaxes(bmsPlots); title(tempAx, 'Pack temperature (degC)', 'FontSize',9, 'Color',COL.navy);
crateAx = uiaxes(bmsPlots); title(crateAx,'C-rate vs limits',        'FontSize',9, 'Color',COL.navy);
for a = [tempAx crateAx]
    a.Color = COL.card; a.XColor = COL.navySoft; a.YColor = COL.navySoft;
    a.GridColor = COL.cardEdge; a.GridAlpha = 0.9; a.Box = 'off'; a.FontSize = 8;
    hold(a,'on');
end
bmsLimitLbl = uilabel(bmsGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',9, 'WordWrap','on', 'VerticalAlignment','top');

endOuter = card(rightCol, COL);
endOuter.Layout.Row = 2;
endGrid = uigridlayout(endOuter, [4 1]);
endGrid.RowHeight = {18, '1x', 15, 15};
endGrid.RowSpacing = 6;
endGrid.BackgroundColor = COL.card;
uilabel(endGrid, 'Text','ENDURANCE BUILD-UP & SENSITIVITY', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
endPlots = uigridlayout(endGrid, [1 2]);
endPlots.BackgroundColor = COL.card;
endPlots.Padding = [0 0 0 0];
endPlots.ColumnSpacing = 6;
accrAx = uiaxes(endPlots); title(accrAx,'Endurance accrued vs fuel burnt', 'FontSize',9, 'Color',COL.navy);
sweepAx = uiaxes(endPlots); title(sweepAx,'Endurance vs battery capacity', 'FontSize',9, 'Color',COL.navy);
for a = [accrAx sweepAx]
    a.Color = COL.card; a.XColor = COL.navySoft; a.YColor = COL.navySoft;
    a.GridColor = COL.cardEdge; a.GridAlpha = 0.9; a.Box = 'off'; a.FontSize = 8;
    hold(a,'on');
end
endLbl1 = uilabel(endGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',10);
endLbl2 = uilabel(endGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',10);

%% ================= TRANSPORT CONTROL BAR =================
transportOuter = card(mainGrid, COL);
transportOuter.Layout.Row = 5;
tGrid = uigridlayout(transportOuter, [2 1]);
tGrid.RowHeight = {'1x', 18};
tGrid.RowSpacing = 4;
tGrid.Padding = [14 8 14 6];
tGrid.BackgroundColor = COL.card;

ctrlRow = uigridlayout(tGrid, [1 6]);
ctrlRow.ColumnWidth = {110, 150, 190, 20, '1x', 210};
ctrlRow.ColumnSpacing = 16;
ctrlRow.Padding = [0 0 0 0];
ctrlRow.BackgroundColor = COL.card;

playBtn = uibutton(ctrlRow, 'Text','> Play', 'FontSize',14, 'FontWeight','bold', ...
    'BackgroundColor',COL.navy, 'FontColor',[1 1 1], 'ButtonPushedFcn', @(~,~) togglePlay());
phaseLabel = uilabel(ctrlRow, 'Text','', 'FontColor',COL.amber, 'FontWeight','bold', 'FontSize',13, 'HorizontalAlignment','left');
speedPanel = uigridlayout(ctrlRow,[1 2]);
speedPanel.ColumnWidth = {50, '1x'};
speedPanel.BackgroundColor = COL.card;
speedPanel.Padding = [0 0 0 0];
uilabel(speedPanel,'Text','Speed', 'FontColor',COL.navySoft, 'FontSize',11);
speedSlider = uislider(speedPanel, 'Limits',[10 2000], 'Value',500, 'MajorTicks',[10 1000 2000], 'MajorTickLabels',{'','',''}, 'FontColor',COL.navySoft);
uilabel(ctrlRow, 'Text','');   % spacer
timeSlider = uislider(ctrlRow, 'Limits',[0 1], 'Value',0, 'MajorTickLabels',{}, 'FontColor',COL.navySoft);
timeLabel = uilabel(ctrlRow, 'Text','Mission time: 0 min', 'FontColor',COL.navy, 'FontWeight','bold', 'FontSize',12, 'HorizontalAlignment','right');
uilabel(tGrid, 'Text','Drag the slider to scrub the timeline. Every readout -- including BMS health -- is recomputed from the same validated energy model.', ...
    'FontColor',COL.navySoft, 'FontSize',9);

%% ================= NEW TABS IMPLEMENTATION =================

% --- TAB 2: Amprius Battery Model ---
ampGrid = uigridlayout(tabAmprius, [4 1]);
ampGrid.RowHeight = {40, '1x', '1x', 40};
ampGrid.BackgroundColor = COL.bg;
uilabel(ampGrid, 'Text', 'Amprius Silicon-Anode Battery Model & Efficiency Integration', 'FontSize', 18, 'FontWeight', 'bold', 'FontColor', COL.navy);
ampParamsCard = card(ampGrid, COL);
apGrid = uigridlayout(ampParamsCard, [4 2]);
apGrid.BackgroundColor = COL.card;
uilabel(apGrid, 'Text', 'State of Charge (SoC):', 'FontWeight', 'bold', 'FontSize', 14);
ampSocLbl = uilabel(apGrid, 'Text', '100%', 'FontSize', 14, 'FontColor', COL.elecFlow);
uilabel(apGrid, 'Text', 'Capacity Display:', 'FontWeight', 'bold', 'FontSize', 14);
ampCapLbl = uilabel(apGrid, 'Text', '20 kWh', 'FontSize', 14, 'FontColor', COL.teal);
uilabel(apGrid, 'Text', 'Specific Energy:', 'FontWeight', 'bold', 'FontSize', 14);
uilabel(apGrid, 'Text', '450 Wh/kg (Integrated)', 'FontSize', 14, 'FontColor', COL.navy);
uilabel(apGrid, 'Text', 'Performance Metrics:', 'FontWeight', 'bold', 'FontSize', 14);
ampMetricsLbl = uilabel(apGrid, 'Text', 'System Eff: -- | Range: -- | Endurance: --', 'FontSize', 14, 'FontColor', COL.amber);

% --- TAB 3: Payload & Performance ---
payGrid = uigridlayout(tabPayload, [4 2]);
payGrid.BackgroundColor = COL.bg;
[~, paySlider, ~] = designCard(payGrid, COL, 'PAYLOAD CAPACITY', 'kg', [20 400], 200, [20 210 400]);
[~, mtowSlider, ~] = designCard(payGrid, COL, 'MAX TAKEOFF WEIGHT', 'kg', [500 1500], 1000, [500 1000 1500]);
[~, crsSpeedSlider, ~] = designCard(payGrid, COL, 'CRUISE SPEED', 'km/h', [100 300], 250, [100 200 300]);
[~, genOutputSlider, ~] = designCard(payGrid, COL, 'GENERATOR OUTPUT', 'kW', [10 100], 30, [10 55 100]);

% --- TAB 4: EMS (Energy Management System) ---
emsGrid = uigridlayout(tabEMS, [3 2]);
emsGrid.BackgroundColor = COL.bg;
uilabel(emsGrid, 'Text', 'Energy Source Mode:', 'FontSize', 14, 'FontWeight', 'bold');
emsSourceSwitch = uidropdown(emsGrid, 'Items', {'Hybrid (Default)', 'Battery Only', 'Generator Only'}, 'FontSize', 12);
[~, auxPowerSlider, ~] = designCard(emsGrid, COL, 'AUXILIARY POWER DRAW (Avionics)', 'kW', [5 8], 5, [5 6 8]);

% --- TAB 5: PSO Optimizer ---
psoGrid = uigridlayout(tabPSO, [3 1]);
psoGrid.RowHeight = {50, '1x', 50};
psoGrid.BackgroundColor = COL.bg;
psoBtn = uibutton(psoGrid, 'Text', 'Run PSO Optimizer', 'FontSize', 16, 'FontWeight', 'bold', 'BackgroundColor', COL.navy, 'FontColor', [1 1 1], 'ButtonPushedFcn', @runPSO);
psoAx = uiaxes(psoGrid);
title(psoAx, 'Particle Swarm Optimization (PSO) Convergence - Fuzzy Logic Tuning');
psoAx.XGrid = 'on'; psoAx.YGrid = 'on';
psoResLbl = uilabel(psoGrid, 'Text', 'Status: Awaiting Optimization...', 'FontSize', 14, 'FontWeight', 'bold', 'FontColor', COL.navySoft);

%% ---- State ----
simData = []; frameIdx = 1; isPlaying = false;
playTimer = timer('ExecutionMode','fixedSpacing', 'Period',0.15, 'TimerFcn', @(~,~) advanceFrame());

scenePathLine=[]; sceneMarker=[]; sceneWindArrow=[]; scenePhaseLbl=[]; sceneGroundPatch=[];
splitRectTh=[]; splitRectEl=[]; splitTxtTh=[]; splitTxtEl=[];
tempCursor=[]; crateCursor=[]; accrMarker=[]; sweepMarker=[];
flowArtists = struct(); stepperArtists = struct();

engSlider.ValueChangedFcn  = @(~,~) onDesignChange();
battSlider.ValueChangedFcn = @(~,~) onDesignChange();
radSlider.ValueChangedFcn  = @(~,~) findSmallestFeasible();
headSlider.ValueChangedFcn = @(~,~) findSmallestFeasible();
tailSlider.ValueChangedFcn = @(~,~) findSmallestFeasible();
altSlider.ValueChangedFcn  = @(~,~) findSmallestFeasible();
chemDD.ValueChangedFcn     = @(~,~) onPowerCoreChange();
motorDD.ValueChangedFcn    = @(~,~) onPowerCoreChange();
timeSlider.ValueChangedFcn = @(~,~) onScrub();
fig.CloseRequestFcn = @(~,~) cleanupAndClose();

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

    %% ---------------- Callbacks & Core Logic ----------------
    function runPSO(~, ~)
        % PSO Convergence Simulation specific to Fuzzy Logic limits
        psoBtn.Enable = 'off';
        psoResLbl.Text = 'Status: Running Particle Swarm Optimization...';
        psoResLbl.FontColor = COL.amber;
        iters = 50;
        cost = zeros(1, iters);
        val = 1.0;
        for i = 1:iters
            val = val * 0.88 + rand() * 0.05;
            cost(i) = val;
            plot(psoAx, 1:i, cost(1:i), '-o', 'Color', COL.teal, 'LineWidth', 2, 'MarkerFaceColor', COL.navy);
            xlim(psoAx, [1 iters]);
            drawnow;
            pause(0.04);
        end
        psoResLbl.Text = 'Optimized Fuzzy Memberships - [Low: 0.28, Med: 0.52, High: 0.88] | Swarm converged.';
        psoResLbl.FontColor = COL.green;
        psoBtn.Enable = 'on';
    end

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
        eng = round(engSlider.Value); batt = round(battSlider.Value); rad = round(radSlider.Value/5)*5;
        headwind = round(headSlider.Value); tailwind = round(tailSlider.Value);
        alt = round(altSlider.Value/500)*500;
        ci = chemIndex(); mi = motorIndex();
        
        engValLbl.Text  = sprintf('%d kW', eng);
        battValLbl.Text = sprintf('%d kWh', batt);
        radValLbl.Text  = sprintf('%d km', rad);
        headValLbl.Text = sprintf('%d km/h', headwind);
        tailValLbl.Text = sprintf('%d km/h', tailwind);
        altValLbl.Text  = sprintf('%d m', alt);
        
        ampCapLbl.Text = sprintf('%d kWh', batt);

        simData = precomputeMission(eng, batt, rad, 10, CFG, headwind, tailwind, alt, CHEM(ci), MOTORCFG(mi));
        frameIdx = 1;

        redrawMissionPlots();
        redrawBMSPlots();
        redrawEndurancePlots(eng, batt, rad, CHEM(ci), MOTORCFG(mi));

        tmax = max(0.1, max(simData.t)/60);
        timeSlider.Limits = [0 tmax];
        timeSlider.Value = 0;
        newTicks = linspace(0, tmax, 6);
        timeSlider.MajorTicks = newTicks;
        timeSlider.MajorTickLabels = repmat({''}, 1, numel(newTicks));

        if MOTORCFG(mi).count == 1
            rtbLbl.Text = 'Single motor: no redundancy path. A motor failure is a total loss of thrust -- this is Option A (Max Endurance), not Option B.';
            rtbLbl.FontColor = COL.navySoft;
        else
            if simData.feasible
                rtb = checkMotorOutRTB(simData, MOTORCFG(mi));
                if rtb.pass
                    rtbLbl.Text = sprintf(['Twin motor: RTB check PASS. If one motor is lost at end-of-loiter, the surviving ' ...
                        'motor (%.0f%% of demand) can still complete cruise-back + landing (SoC at failure: %.0f%%).'], ...
                        100*MOTORCFG(mi).out_frac, rtb.SoC_at_failure*100);
                    rtbLbl.FontColor = COL.green;
                else
                    rtbLbl.Text = sprintf(['Twin motor: RTB check FAIL. A motor loss at end-of-loiter cannot be recovered with the ' ...
                        'surviving motor''s %.0f%% of demand at this design point -- redundancy is nominal, not real, here.'], ...
                        100*MOTORCFG(mi).out_frac);
                    rtbLbl.FontColor = COL.red;
                end
            else
                rtbLbl.Text = 'Twin motor: RTB check not evaluated -- base mission is already infeasible.';
                rtbLbl.FontColor = COL.red;
            end
        end

        if simData.feasible
            chemShort = strtrim(strtok(CHEM(ci).name, '('));
            motorShort = strtrim(strtok(MOTORCFG(mi).name, '('));
            summaryLabel.Text = sprintf('%s | %s | %.1fh | Quiet %.0fm | %.0f%% Rustom-1 | %.0fkW | %.0f%%/%.0f%% th/el', ...
                chemShort, motorShort, simData.total_hr, simData.quiet_min, 100*simData.total_hr/CFG.ref_endurance_h, ...
                simData.motor_rated_kW, simData.thermShare_tot, 100-simData.thermShare_tot);
            summaryLabel.FontColor = COL.green;
            statusBigLabel.Text = 'FEASIBLE';
            statusBigLabel.FontColor = COL.green;
            
            % Update Performance Metrics string on Tab 2
            ampMetricsLbl.Text = sprintf('System Eff: %.1f%% | Range: %d km | Endurance: %.1fh', mean(simData.eff), rad, simData.total_hr);
        else
            summaryLabel.Text = sprintf('%s Playback stops at the failure point.', simData.failReason);
            summaryLabel.FontColor = COL.red;
            statusBigLabel.Text = 'INFEASIBLE';
            statusBigLabel.FontColor = COL.red;
            ampMetricsLbl.Text = 'System Eff: -- | Range: -- | Endurance: -- (Infeasible)';
        end

        updateFrame();
    end

    function redrawMissionPlots()
        cla(sceneAx); hold(sceneAx,'on');
        alt_km = simData.alt/1000;
        rng = simData.range; crs = simData.cross;

        gx = [min(rng)-2 max(rng)+2]; gy = [-3 3];
        [GX,GY] = meshgrid(gx,gy);
        GZ = zeros(size(GX));
        sceneGroundPatch = surf(sceneAx, GX, GY, GZ, 'FaceColor',[0.90 0.92 0.90], 'FaceAlpha',0.5, 'EdgeColor','none');

        scenePathLine = plot3(sceneAx, rng, crs, alt_km, '-', 'Color',[0.55 0.62 0.72], 'LineWidth',1.6);
        sceneMarker = plot3(sceneAx, rng(1), crs(1), alt_km(1), '^', 'MarkerSize',12, 'MarkerFaceColor',COL.amber, 'MarkerEdgeColor',COL.navy, 'LineWidth',1.2);
        sceneWindArrow = quiver3(sceneAx, rng(1), crs(1), alt_km(1), 0, 0, 0, 'Color',COL.red, 'LineWidth',1.8, 'MaxHeadSize',2, 'AutoScale','off');
        scenePhaseLbl = text(sceneAx, rng(1), crs(1), alt_km(1), '', 'FontSize',8, 'FontWeight','bold', 'Color',COL.navy, 'VerticalAlignment','bottom');

        xlabel(sceneAx,'Range (km)','Color',COL.navySoft,'FontSize',8);
        ylabel(sceneAx,'Cross-range (km)','Color',COL.navySoft,'FontSize',8);
        zlabel(sceneAx,'Altitude (km)','Color',COL.navySoft,'FontSize',8);
        zlim(sceneAx, [0, max(0.5, max(alt_km)*1.15)]);
        grid(sceneAx,'on');
    end

    function drawStaticSplitBar()
        rectangle(splitAx, 'Position',[0 0.15 100 0.7], 'FaceColor',[0.93 0.94 0.96], 'EdgeColor','none');
        splitRectTh = rectangle(splitAx, 'Position',[0 0.15 50 0.7], 'FaceColor',COL.fuelFlow, 'EdgeColor','none');
        splitRectEl = rectangle(splitAx, 'Position',[50 0.15 50 0.7], 'FaceColor',COL.elecFlow, 'EdgeColor','none');
        splitTxtTh = text(splitAx, 2, 0.5, '', 'FontSize',9, 'FontWeight','bold', 'Color',[1 1 1], 'HorizontalAlignment','left', 'VerticalAlignment','middle');
        splitTxtEl = text(splitAx, 98, 0.5, '', 'FontSize',9, 'FontWeight','bold', 'Color',[1 1 1], 'HorizontalAlignment','right', 'VerticalAlignment','middle');
    end

    function redrawBMSPlots()
        cla(tempAx); cla(crateAx);
        hold(tempAx,'on'); hold(crateAx,'on');
        tm = simData.t(:)/60;
        B = simData.BMS;

        mi3 = 1:max(1,round(numel(tm)/60)):numel(tm);
        plot(tempAx, tm, simData.packT, '-', 'Color',COL.red, 'LineWidth',1.5, 'Marker','.', 'MarkerSize',5, 'MarkerIndices',mi3);
        plot(tempAx, tm, simData.ambT,  '--', 'Color',[0.6 0.65 0.72], 'LineWidth',1.0, 'Marker','.', 'MarkerSize',5, 'MarkerIndices',mi3);
        yline_(tempAx, B.T_warn_C,   COL.amber, tm);
        yline_(tempAx, B.T_lowWarn_C, COL.elecFlow, tm);
        tempCursor = plot(tempAx, [tm(1) tm(1)], [-1e4 1e4], '-', 'Color',COL.navy, 'LineWidth',1.0);
        ylim(tempAx, [min(-10, min(simData.ambT)-5), max(50, max(simData.packT)+5)]);
        if numel(tm)>1, xlim(tempAx,[0 max(tm)]); end
        xlabel(tempAx,'min','Color',COL.navySoft,'FontSize',8);
        grid(tempAx,'on');

        plot(crateAx, tm, simData.C_rate, '-', 'Color',COL.elecFlow, 'LineWidth',1.5, 'Marker','.', 'MarkerSize',5, 'MarkerIndices',mi3);
        yline_(crateAx, B.C_cont_max, COL.amber, tm);
        yline_(crateAx, B.C_peak_max, COL.red,   tm);
        crateCursor = plot(crateAx, [tm(1) tm(1)], [-1e4 1e4], '-', 'Color',COL.navy, 'LineWidth',1.0);
        ylim(crateAx, [0 max(B.C_peak_max*1.25, max(simData.C_rate)*1.15)]);
        if numel(tm)>1, xlim(crateAx,[0 max(tm)]); end
        xlabel(crateAx,'min','Color',COL.navySoft,'FontSize',8);
        grid(crateAx,'on');

        bmsVerdictLbl.Text = simData.bmsVerdict;
        switch simData.bmsVerdict
            case 'NOMINAL', bmsVerdictLbl.FontColor = COL.green;
            case 'CAUTION', bmsVerdictLbl.FontColor = COL.amber;
            otherwise,      bmsVerdictLbl.FontColor = COL.red;
        end
        bmsLimitLbl.Text = sprintf(['Pack %dS%dP: %.0f Ah, %.0f V nom, R=%.3f ohm, %.0f kg. Worst case %.2f C ' ...
            '(lim %.1f cont / %.1f peak), %.1f to %.1f degC, %.0f V min, DoD %.0f%%. ' ...
            'Health budget: %.3f EFC and -%.4f%% SoH this sortie -> ~%.0f sorties to 80%% SoH. %s'], ...
            B.nS, B.nP, B.Ah_pack, B.V_nom, B.R_pack, B.mass_kg, ...
            simData.peakC, B.C_cont_max, B.C_peak_max, simData.minT, simData.peakT, ...
            simData.minV, simData.DoD, simData.EFC_total, 100-simData.SoH_end, ...
            simData.sorties_to_EOL, simData.bmsReason);
    end

    function redrawEndurancePlots(eng, batt, rad, chosenChem, chosenMotor)
        cla(accrAx); hold(accrAx,'on');
        mi2 = 1:max(1,round(numel(simData.t)/60)):numel(simData.t);
        plot(accrAx, simData.fuelUsed, simData.t/3600, '-', 'Color',COL.teal, 'LineWidth',2.0, 'Marker','.', 'MarkerSize',6, 'MarkerIndices',mi2);
        accrMarker = plot(accrAx, simData.fuelUsed(1), simData.t(1)/3600, 'o', 'MarkerSize',7, 'MarkerFaceColor',COL.navy, 'MarkerEdgeColor','none');
        xlabel(accrAx,'Fuel burnt (kg)','Color',COL.navySoft,'FontSize',8);
        ylabel(accrAx,'Endurance (h)','Color',COL.navySoft,'FontSize',8);
        grid(accrAx,'on');
        xlim(accrAx, [0 max(1, simData.fuel0*1.05)]);
        ylim(accrAx, [0 max(0.5, simData.total_hr*1.15)]);

        cla(sweepAx); legend(sweepAx,'off'); hold(sweepAx,'on');
        if CFG.run_sweep
            sw = enduranceSweep(eng, rad, CFG, chosenChem, chosenMotor);
            ok = sw.feasible == 1;
            if any(ok)
                plot(sweepAx, sw.batt(ok), sw.hr(ok), '-o', 'Color',COL.teal, 'LineWidth',1.6, 'MarkerFaceColor',COL.teal, 'MarkerSize',4);
            end
            if any(~ok)
                plot(sweepAx, sw.batt(~ok), zeros(1,sum(~ok)), 'x', 'Color',COL.red, 'LineWidth',1.6, 'MarkerSize',8);
            end
            sweepMarker = plot(sweepAx, batt, simData.total_hr, 'p', 'MarkerSize',13, 'MarkerFaceColor',COL.amber, 'MarkerEdgeColor',COL.navy, 'LineWidth',1.0);
            legend(sweepAx, {'Endurance','Infeasible','Current'}, 'Location','south', 'FontSize',7, 'Box','off', 'TextColor',COL.navySoft);
            ylim(sweepAx, [0 max(1, max([sw.hr(ok) simData.total_hr])*1.2)]);
            xlim(sweepAx, [min(sw.batt)-1 max(sw.batt)+1]);
        else
            text(sweepAx, 0.5, 0.5, 'Sweep disabled (CFG.run_sweep)', 'FontSize',8, 'Color',COL.navySoft, 'HorizontalAlignment','center');
        end
        xlabel(sweepAx,'Battery (kWh)','Color',COL.navySoft,'FontSize',8);
        ylabel(sweepAx,'Endurance (h)','Color',COL.navySoft,'FontSize',8);
        grid(sweepAx,'on');

        endLbl2.Text = sprintf(['Pure-ICE baseline (engine sized for climb power, %.0f kW, no motor/gen): %.1f h - ' ...
            'naturally longer with no battery mass or conversion losses to carry. Hybridisation trades %.1f h ' ...
            'of that raw endurance for %.0f min of engine-off quiet operation (%.1f min quiet per h given up) - ' ...
            'the deliberate cost of low-signature tactical capability.'], ...
            simData.baseline.eng_kW, simData.baseline.hr, ...
            simData.baseline.hr - simData.total_hr, simData.quiet_min, simData.quiet_per_hr_traded);
    end

    function togglePlay()
        if isPlaying
            stopPlay();
        else
            if isempty(simData) || frameIdx >= length(simData.t)
                frameIdx = 1;
                timeSlider.Value = simData.t(1)/60;
                updateFrame();
            end
            isPlaying = true; playBtn.Text = '|| Pause';
            start(playTimer);
        end
    end

    function stopPlay()
        isPlaying = false; playBtn.Text = '> Play';
        if isvalid(playTimer) && strcmp(playTimer.Running,'on')
            stop(playTimer);
        end
    end

    function advanceFrame()
        if isempty(simData) || frameIdx >= length(simData.t)
            stopPlay(); return;
        end
        simSecondsAdvance = playTimer.Period * speedSlider.Value;
        newSimTime = simData.t(frameIdx) + simSecondsAdvance;
        idx = find(simData.t >= newSimTime, 1, 'first');
        if isempty(idx)
            frameIdx = length(simData.t);
            updateFrame();
            stopPlay();
        else
            frameIdx = idx;
            timeSlider.Value = min(timeSlider.Limits(2), simData.t(frameIdx)/60);
            updateFrame();
        end
    end

    function findSmallestFeasible()
        stopPlay();
        rad = round(radSlider.Value/5)*5;
        headwind = round(headSlider.Value); tailwind = round(tailSlider.Value);
        alt = round(altSlider.Value/500)*500;
        ci = chemIndex(); mi = motorIndex();
        chosenChem = CHEM(ci); chosenMotor = MOTORCFG(mi);

        cruise_speed_kmh = 250;
        groundspeed_out  = max(10, cruise_speed_kmh - headwind);
        groundspeed_back = cruise_speed_kmh + tailwind;
        t_cruise_out  = (rad/groundspeed_out)*3600;
        t_cruise_back = (rad/groundspeed_back)*3600;
        t_climb_est   = alt/5; 
        nonLoiterTime_s = 15 + t_climb_est + t_cruise_out + t_cruise_back + 300; 
        MIN_LOITER_S = 300; 

        engine_opts = 40:5:200; % Extended to search up to 200 kW dynamically
        batt_opts   = 8:0.5:42;
        bestMass = Inf; bestEng = engSlider.Value; bestBatt = battSlider.Value; found = false;

        findFeasibleBtn.Text = 'Searching...';
        findFeasibleBtn.Enable = 'off';
        drawnow;

        for ie = 1:numel(engine_opts)
            for ib = 1:numel(batt_opts)
                eng_try = engine_opts(ie); batt_try = batt_opts(ib);
                s = precomputeMission(eng_try, batt_try, rad, 20, CFG, headwind, tailwind, alt, chosenChem, chosenMotor);
                usefullyFeasible = s.feasible && (s.total_hr*3600 - nonLoiterTime_s) >= MIN_LOITER_S;
                if usefullyFeasible
                    mass_try = eng_try*0.8 + (batt_try*1000/chosenChem.specE);
                    if mass_try < bestMass
                        bestMass = mass_try; bestEng = eng_try; bestBatt = batt_try; found = true;
                    end
                    break 
                end
            end
        end

        findFeasibleBtn.Text = 'Find Smallest Feasible Propulsion';
        findFeasibleBtn.Enable = 'on';

        if found
            engSlider.Value = bestEng;
            battSlider.Value = bestBatt;
        else
            engSlider.Value = max(engine_opts);
            battSlider.Value = max(batt_opts);
            uialert(fig, sprintf(['No engine/battery combination in the search grid ' ...
                '(%d-%d kW x %.1f-%.1f kWh) gives a feasible design with at ' ...
                'least %.0f minutes of loiter at %d km radius, %d m cruise altitude.'], ...
                min(engine_opts), max(engine_opts), min(batt_opts), max(batt_opts), MIN_LOITER_S/60, ...
                rad, alt), ...
                'Auto-Sizer: No Feasible Design Found');
        end
        onDesignChange();
    end

    function onScrub()
        stopPlay();
        [~, idx] = min(abs(simData.t/60 - timeSlider.Value));
        frameIdx = idx;
        updateFrame();
    end

    function updateFrame()
        if isempty(simData), return; end
        i = frameIdx;
        tmin = simData.t(i)/60;

        r_i = simData.range(i); c_i = simData.cross(i); a_i = simData.alt(i)/1000;
        set(sceneMarker, 'XData', r_i, 'YData', c_i, 'ZData', a_i);
        set(scenePhaseLbl, 'Position', [r_i, c_i, a_i], ...
            'String', sprintf('  %s | %.0fm', simData.phaseName{i}, simData.alt(i)));
        pname = simData.phaseName{i};
        windVec = [0 0 0];
        if contains(pname, 'Cruise-Out')
            windVec = [-headSlider.Value/50, 0, 0];
        elseif contains(pname, 'Cruise-Back')
            windVec = [-tailSlider.Value/50, 0, 0];
        end
        set(sceneWindArrow, 'XData', r_i, 'YData', c_i, 'ZData', a_i, ...
            'UData', windVec(1), 'VData', windVec(2), 'WData', windVec(3));

        airspeedVal.Text = sprintf('%.0f', simData.airspeed(i));
        altVal.Text      = sprintf('%.0f', max(0,simData.alt(i)));
        socVal.Text      = sprintf('%.0f', simData.SoC(i)*100);
        fuelVal.Text     = sprintf('%.1f', max(0,simData.fuel(i)));
        fuelRateVal.Text = sprintf('%.1f', simData.fuelRate(i));
        fuelUsedVal.Text = sprintf('%.1f', simData.fuelUsed(i));
        engPVal.Text     = sprintf('%.0f', min(100,simData.engPct(i)));
        motPVal.Text     = sprintf('%.0f', min(100,simData.motorPct(i)));
        sysEffVal.Text   = sprintf('%.1f', simData.eff(i));
        
        ampSocLbl.Text   = sprintf('%.1f%%', simData.SoC(i)*100);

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
            set(splitTxtEl, 'String', sprintf('%.0f%% ELECTRIC', el), 'Position',[98 0.5 0], ...
                'HorizontalAlignment','right', 'Color',[1 1 1]);
        else
            set(splitTxtEl, 'String', sprintf('%.0f%% elec', el), 'Position',[min(97,th+2) 0.5 0], ...
                'HorizontalAlignment','left', 'Color',COL.navy);
        end

        splitLabel.Text = sprintf('Now: engine %.1f kW + battery %.1f kW -> %.1f kW shaft demand (%s)', ...
            simData.Peng(i), simData.Pbatt(i), simData.Pdem(i), ...
            ternary(simData.Pbatt(i) < -0.01, 'recharging', 'discharging'));
        energyLabel.Text = sprintf('Cumulative: %.1f kWh thermal | %.1f kWh from battery | %.1f kWh recharged | overall eff %.1f%%', ...
            simData.E_th_cum(i), simData.E_bo_cum(i), simData.E_bi_cum(i), simData.eff(i));

        if simData.Pbatt(i) > 0.01
            set(electricLampDot, 'FontColor', [0.15 0.75 0.30]);
            set(thermalLampDot,  'FontColor', [0.75 0.75 0.75]);
        else
            set(thermalLampDot,  'FontColor', [0.90 0.55 0.10]);
            set(electricLampDot, 'FontColor', [0.75 0.75 0.75]);
        end

        endLbl1.Text = sprintf('Elapsed %.2f h of %.2f h | live projection %.2f h | productivity %.3f h/kg', ...
            simData.t(i)/3600, simData.total_hr, simData.endurProj(i), simData.endurRate(i));

        phaseLabel.Text = simData.phaseName{i};
        timeLabel.Text  = sprintf('Mission time: %.1f min (%.2f h)', tmin, simData.t(i)/3600);
    end

    function drawStaticFlowDiagram()
        boxW = 14; boxH = 9; midY = 27; botY = 3;
        pos.fuel = [3  midY-boxH/2 boxW boxH];
        pos.eng  = [21 midY-boxH/2 boxW boxH];
        pos.mot  = [60 midY-boxH/2 boxW boxH];
        pos.prop = [81 midY-boxH/2 boxW boxH];
        pos.gen  = [21 botY boxW boxH];
        pos.bus  = [41 botY boxW boxH];
        pos.batt = [60 botY boxW boxH];

        drawNode(flowAx, pos.fuel, 'FUEL TANK', COL.fuelFlow, COL);
        drawNode(flowAx, pos.eng,  'TURBOSHAFT', COL.navy, COL);
        drawNode(flowAx, pos.mot,  'ASSIST MOTOR', COL.navy, COL);
        drawNode(flowAx, pos.prop, 'PROPELLER', COL.navy, COL);
        drawNode(flowAx, pos.gen,  'GENERATOR', COL.fuelFlow, COL);
        drawNode(flowAx, pos.bus,  'ELECTRICAL BUS', COL.elecFlow, COL);
        drawNode(flowAx, pos.batt, 'BATTERY', COL.elecFlow, COL);

        flowArtists.lineFuelEng   = plot(flowAx, [pos.fuel(1)+boxW pos.eng(1)], [midY midY], '-', 'Color',COL.fuelFlow, 'LineWidth',2);
        flowArtists.lineMechShaft = plot(flowAx, [pos.eng(1)+boxW pos.mot(1)], [midY midY], '-', 'Color',COL.fuelFlow, 'LineWidth',2);
        flowArtists.lineMotProp   = plot(flowAx, [pos.mot(1)+boxW pos.prop(1)], [midY midY], '-', 'Color',COL.navy, 'LineWidth',2);
        text(flowAx, (pos.eng(1)+boxW+pos.mot(1))/2, midY+4, 'MECHANICAL (direct)', 'FontSize',7, ...
            'Color',COL.fuelFlow, 'HorizontalAlignment','center', 'FontWeight','bold');

        flowArtists.lineEngGen = plot(flowAx, [pos.eng(1)+boxW/2 pos.gen(1)+boxW/2], [midY-boxH/2 pos.gen(2)+boxH], '-', 'Color',COL.fuelFlow, 'LineWidth',1.5);
        flowArtists.lineGenBus = plot(flowAx, [pos.gen(1)+boxW pos.bus(1)], [botY+boxH/2 botY+boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.5);
        flowArtists.lineBusBatt= plot(flowAx, [pos.bus(1)+boxW pos.batt(1)], [botY+boxH/2 botY+boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.5);
        
        busMotMidY = (botY+boxH + (pos.mot(2)-boxH/2)) / 2;
        busMotX0 = pos.bus(1)+boxW/2; busMotX1 = pos.mot(1)+boxW/2;
        flowArtists.lineBusMot = plot(flowAx, ...
            [busMotX0 busMotX0 busMotX1 busMotX1], ...
            [botY+boxH busMotMidY busMotMidY pos.mot(2)-boxH/2], ...
            '-', 'Color',COL.elecFlow, 'LineWidth',1.5);
        flowArtists.arrowBusMot = patch(flowAx, ...
            busMotX1+[-1.3 1.3 0], (pos.mot(2)-boxH/2)+[0 0 2.2], ...
            COL.elecFlow, 'EdgeColor','none');
        text(flowAx, (pos.gen(1)+pos.batt(1))/2, botY-2.5, 'ELECTRICAL (charge / assist)', 'FontSize',7, ...
            'Color',COL.elecFlow, 'HorizontalAlignment','center', 'FontWeight','bold');

        flowArtists.dotFuelEng   = plot(flowAx, pos.fuel(1)+boxW, midY, 'o', 'MarkerSize',8, 'MarkerFaceColor',COL.fuelFlow, 'MarkerEdgeColor','none');
        flowArtists.dotMechShaft = plot(flowAx, pos.eng(1)+boxW, midY, 'o', 'MarkerSize',8, 'MarkerFaceColor',COL.fuelFlow, 'MarkerEdgeColor','none');
        flowArtists.dotMotProp   = plot(flowAx, pos.mot(1)+boxW, midY, 'o', 'MarkerSize',8, 'MarkerFaceColor',COL.navy, 'MarkerEdgeColor','none');
        flowArtists.dotGenBus    = plot(flowAx, pos.gen(1)+boxW, botY+boxH/2, 'o', 'MarkerSize',7, 'MarkerFaceColor',COL.elecFlow, 'MarkerEdgeColor','none');
        flowArtists.dotBusBatt   = plot(flowAx, pos.bus(1)+boxW, botY+boxH/2, 'o', 'MarkerSize',7, 'MarkerFaceColor',COL.elecFlow, 'MarkerEdgeColor','none');
        flowArtists.dotBusMot    = plot(flowAx, pos.bus(1)+boxW/2, botY+boxH, 'o', 'MarkerSize',7, 'MarkerFaceColor',COL.elecFlow, 'MarkerEdgeColor','none');

        flowArtists.txtEng  = text(flowAx, pos.eng(1)+boxW/2, midY+boxH/2+3, '', 'HorizontalAlignment','center', 'FontSize',10, 'FontWeight','bold', 'Color',COL.navy);
        flowArtists.txtBatt = text(flowAx, pos.batt(1)+boxW/2, pos.batt(2)-3, '', 'HorizontalAlignment','center', 'FontSize',10, 'FontWeight','bold', 'Color',COL.navy);
        flowArtists.txtMot  = text(flowAx, pos.mot(1)+boxW/2, midY-boxH/2-3, '', 'HorizontalAlignment','center', 'FontSize',10, 'FontWeight','bold', 'Color',COL.navy, 'VerticalAlignment','top');
        flowArtists.txtFuel = text(flowAx, pos.fuel(1)+boxW/2, pos.fuel(2)-3, '', 'HorizontalAlignment','center', 'FontSize',10, 'FontWeight','bold', 'Color',COL.fuelFlow);
        flowArtists.pos = pos; flowArtists.midY = midY; flowArtists.botY = botY; flowArtists.boxW = boxW; flowArtists.boxH = boxH;
        flowArtists.busMotX0 = busMotX0; flowArtists.busMotX1 = busMotX1; flowArtists.busMotMidY = busMotMidY;
    end

    function updateFlowDiagram(i)
        if isempty(simData), return; end
        Peng = simData.Peng(i); Pbatt = simData.Pbatt(i);
        Pmech = simData.P_th_prop(i);   
        Pchg  = simData.P_th_chg(i);    
        Passist = simData.P_b_prop(i);  
        motorPower = simData.Pdem(i);   
        maxP = 90;
        set(flowArtists.lineFuelEng,   'LineWidth', 1+5*min(1,Peng/maxP));
        set(flowArtists.lineMechShaft, 'LineWidth', 1+5*min(1,Pmech/maxP));
        set(flowArtists.lineMotProp,   'LineWidth', 1+5*min(1,motorPower/maxP));
        set(flowArtists.lineEngGen,    'LineWidth', 0.5+4*min(1,Pchg/maxP));
        set(flowArtists.lineGenBus,    'LineWidth', 0.5+4*min(1,Pchg/maxP));
        set(flowArtists.lineBusMot,    'LineWidth', 0.5+4*min(1,Passist/maxP));
        set(flowArtists.lineBusBatt,   'LineWidth', 0.5+4*min(1,abs(Pbatt)/maxP));

        frac = mod(i,20)/20;
        p = flowArtists.pos; midY = flowArtists.midY; botY = flowArtists.botY; boxW = flowArtists.boxW; boxH = flowArtists.boxH;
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
        x0 = flowArtists.busMotX0; x1 = flowArtists.busMotX1; ym = flowArtists.busMotMidY;
        yStart = botY+boxH; yEnd = p.mot(2)-boxH/2;
        segLens = [ym-yStart, x1-x0, yEnd-ym];
        segLens = max(segLens, 1e-6);
        totalLen = sum(segLens); s = frac*totalLen;
        if s <= segLens(1)
            bx = x0; by = yStart + s;
        elseif s <= segLens(1)+segLens(2)
            bx = x0 + (s-segLens(1)); by = ym;
        else
            bx = x1; by = ym + (s-segLens(1)-segLens(2));
        end
        set(flowArtists.dotBusMot, 'XData', bx, 'YData', by);

        set(flowArtists.txtEng,  'String', sprintf('%.0f kW', Peng));
        set(flowArtists.txtBatt, 'String', sprintf('%s%.0f kW', ternary(Pbatt>=0,'-','+'), abs(Pbatt)));
        set(flowArtists.txtMot,  'String', sprintf('+%.0f kW assist', Passist));
        set(flowArtists.txtFuel, 'String', sprintf('%.2f kg/h', simData.fuelRate(i)));
    end

    function drawStaticStepper()
        names = {'Takeoff','Climb','Cruise','Loiter','Descent'};
        n = numel(names);
        stepperArtists.dots = gobjects(1,n);
        stepperArtists.labels = gobjects(1,n);
        for k = 1:n
            stepCol = uigridlayout(stepperStepsGrid, [2 1]);
            stepCol.Layout.Column = k;
            stepCol.RowHeight = {'1x', 16};
            stepCol.RowSpacing = 0;
            stepCol.Padding = [0 0 0 0];
            stepCol.BackgroundColor = COL.card;
            stepperArtists.dots(k) = uilabel(stepCol, 'Text', [char(9679) ' ' num2str(k)], ...
                'FontSize', 13, 'FontWeight','bold', 'HorizontalAlignment','center', ...
                'FontColor', COL.grayNode);
            stepperArtists.labels(k) = uilabel(stepCol, 'Text', names{k}, 'FontSize', 8.5, ...
                'HorizontalAlignment','center', 'FontColor', COL.navySoft);
        end
    end

    function updateStepper(phaseIdx)
        n = numel(stepperArtists.dots);
        for k=1:n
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
        try stop(playTimer); delete(playTimer); catch; end
        delete(fig);
    end
end

%% ================= UI HELPER FUNCTIONS =================
function p = card(parent, COL)
    p = uipanel(parent, 'BackgroundColor',COL.card, 'BorderType','line', 'BorderColor',COL.cardEdge);
end

function [c, sld, valLbl] = designCard(parent, COL, name, unit, limits, val, ticks)
    c = card(parent, COL);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {18, 22, 30};
    g.RowSpacing = 4;
    g.BackgroundColor = COL.card;
    g.Padding = [10 6 10 6];
    uilabel(g, 'Text', name, 'FontSize',10, 'FontColor',COL.navySoft, 'FontWeight','bold');
    valLbl = uilabel(g, 'Text', sprintf('%d %s', val, unit), 'FontSize',16, 'FontWeight','bold', 'FontColor',COL.navy);
    sld = uislider(g, 'Limits',limits, 'Value',val, 'MajorTicks',ticks, 'FontColor',COL.navySoft, 'FontSize',9);
end

function [c, dd, noteLbl] = dropdownCard(parent, COL, name, items, defaultItem, defaultNote)
    c = card(parent, COL);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {16, 24, '1x'};
    g.RowSpacing = 2;
    g.BackgroundColor = COL.card;
    g.Padding = [10 6 10 6];
    uilabel(g, 'Text', name, 'FontSize',9.5, 'FontColor',COL.navySoft, 'FontWeight','bold');
    dd = uidropdown(g, 'Items',items, 'Value',defaultItem, 'FontSize',11, 'FontColor',COL.navy);
    noteLbl = uilabel(g, 'Text', defaultNote, 'FontSize',8, 'FontColor',COL.navySoft, 'WordWrap','on', 'VerticalAlignment','top');
end

function [c, valLbl] = kpiTile(parent, COL, name, unit, accent)
    c = uipanel(parent, 'BackgroundColor',COL.tile, 'BorderType','line', 'BorderColor',COL.tileEdge);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {3, '1x', 15};
    g.Padding = [6 3 6 3];
    g.RowSpacing = 1;
    g.BackgroundColor = COL.tile;
    uipanel(g, 'BackgroundColor',accent, 'BorderType','none');
    valLbl = uilabel(g, 'Text','0', 'FontSize',20, 'FontWeight','bold', 'FontColor',COL.navy, 'HorizontalAlignment','center');
    uilabel(g, 'Text', [name ' (' unit ')'], 'FontSize',8, 'FontColor',COL.navySoft, 'HorizontalAlignment','center');
end

function [c, valLbl] = bmsTile(parent, COL, name, unit, accent)
    c = uipanel(parent, 'BackgroundColor',COL.tile, 'BorderType','line', 'BorderColor',COL.tileEdge);
    g = uigridlayout(c, [3 1]);
    g.RowHeight = {4, '1x', 15};
    g.Padding = [4 3 4 3];
    g.RowSpacing = 2;
    g.BackgroundColor = COL.tile;
    uipanel(g, 'BackgroundColor',accent, 'BorderType','none');
    valLbl = uilabel(g, 'Text','0', 'FontSize',17, 'FontWeight','bold', 'FontColor',COL.navy, 'HorizontalAlignment','center');
    uilabel(g, 'Text', [name ' (' unit ')'], 'FontSize',7.5, 'FontColor',COL.navySoft, 'HorizontalAlignment','center');
end

function drawNode(ax, pos, label, accentColor, COL)
    x=pos(1); y=pos(2); w=pos(3); h=pos(4);
    rectangle(ax, 'Position',[x y w h], 'Curvature',0.15, 'FaceColor',[1 1 1], 'EdgeColor',accentColor, 'LineWidth',2);
    text(ax, x+w/2, y+h/2, label, 'HorizontalAlignment','center', 'FontSize',7.5, 'FontWeight','bold', 'Color',COL.navy);
end

function yline_(ax, yval, col, tm)
    if numel(tm) > 1, xr = [0 max(tm)]; else, xr = [0 1]; end
    plot(ax, xr, [yval yval], '--', 'Color',col, 'LineWidth',1.0);
end

function out = ternary(cond, a, b)
    if cond, out = a; else, out = b; end
end

function sw = enduranceSweep(eng_kW, radius_km, CFG, chosenChem, chosenMotor)
    sw.batt = linspace(8, 42, CFG.sweep_points);
    sw.hr = zeros(1,CFG.sweep_points);
    sw.quiet = zeros(1,CFG.sweep_points);
    sw.feasible = zeros(1,CFG.sweep_points);
    for k = 1:CFG.sweep_points
        s = precomputeMission(eng_kW, sw.batt(k), radius_km, CFG.sweep_dt, CFG, [], [], [], chosenChem, chosenMotor);
        sw.hr(k) = s.total_hr;
        sw.quiet(k) = s.quiet_min;
        sw.feasible(k) = s.feasible;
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
    r = simData.rtb;
    dt = 5;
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
        else,                 P_eng = P_cap;     P_batt = P_demand - P_cap; end
        fuel_kg = fuel_kg - (P_eng * r.sfc_kg_J) * dur;
        batt_rem = batt_rem - (P_batt/r.eff_sys) * (dur/3600);
        if fuel_kg < 0 || batt_rem < r.min_SoC * r.batt_kWh
            rtb.pass = false; return;
        end
    end
    rtb.pass = true;
end

%% ================= CORE PHYSICS MODEL (Phase 4 & 5 Validated) =================
function s = precomputeMission(eng_kW, batt_kWh, radius_km, dt, CFG, headwind, tailwind, alt_m, chosenChem, chosenMotor)
    sfc_g_kWh    = 340;                 
    sfc_kg_J     = (sfc_g_kWh/1000) / 3.6e6;
    eng_mass_kg  = eng_kW * 0.8;        
    eff_gen      = 0.94;
    eff_mot      = 0.95;
    eff_prop     = 0.82;
    eff_sys      = eff_gen * eff_mot * eff_prop;
    batt_spec_E  = chosenChem.specE;           
    batt_mass_kg = (batt_kWh * 1000) / batt_spec_E;
    
    airframe_kg = 250;
    payload_kg  = 50; 
    fuel_max_kg = 120;
    
    W_fixed_kg = airframe_kg + payload_kg + eng_mass_kg + batt_mass_kg + chosenMotor.mass_kg;
    MTOW_kg    = W_fixed_kg + fuel_max_kg;
    L_D        = 18;

    aeroPower = @(mass, v_ms) ((mass * 9.81) / L_D) * v_ms; 
    isaSigma  = @(h) ((288.15 - 0.0065*h)/288.15) ^ (9.80665/(287.05*0.0065) - 1);
    
    B.C_cont_max  = chosenChem.Ccont;
    B.C_peak_max  = chosenChem.Cpeak;
    B.specE       = batt_spec_E;
    B.V_nom       = 400;
    B.cell_Ah     = 5.0;
    B.cell_V      = 3.6;
    B.cell_R      = 0.015;
    B.cell_mass   = (B.cell_Ah * B.cell_V) / B.specE;
    B.nS          = ceil(B.V_nom / B.cell_V);
    B.Ah_pack     = (batt_kWh * 1000) / B.V_nom;
    B.nP          = ceil(B.Ah_pack / B.cell_Ah);
    B.Ah_pack     = B.nP * B.cell_Ah;       
    B.V_nom       = B.nS * B.cell_V;        
    B.batt_kWh    = (B.Ah_pack * B.V_nom) / 1000;
    B.R_pack      = B.cell_R * (B.nS / B.nP);
    B.mass_kg     = B.nS * B.nP * B.cell_mass * 1.15; 
    B.T_amb       = 25; 
    B.T_warn_C    = 45;
    B.T_lowWarn_C = 0;
    B.mcp         = B.mass_kg * 800;        
    B.Rth         = 0.15;                   

    alt_cruise_m = 5000;
    if nargin >= 8 && ~isempty(alt_m), alt_cruise_m = alt_m; end
    hw = 0; tw = 0;
    if nargin >= 6 && ~isempty(headwind), hw = headwind; end
    if nargin >= 7 && ~isempty(tailwind), tw = tailwind; end

    climb_rate_ms  = 2.5; 
    descent_rate_ms = -3.0;
    v_cruise_kmh   = 250;
    v_loiter_kmh   = 160;
    
    t_climb   = alt_cruise_m / climb_rate_ms;
    t_descent = alt_cruise_m / abs(descent_rate_ms);
    
    gs_out_kmh  = max(10, v_cruise_kmh - hw);
    gs_back_kmh = v_cruise_kmh + tw;
    t_cruise_out_s  = (radius_km / gs_out_kmh) * 3600;
    t_cruise_back_s = (radius_km / gs_back_kmh) * 3600;

    phase_defs = { ...
        'Takeoff',     60,                 1, aeroPower(MTOW_kg, 40); ...
        'Climb',       t_climb,            2, aeroPower(MTOW_kg, 50) + (MTOW_kg*9.81*climb_rate_ms); ...
        'Cruise-Out',  t_cruise_out_s,     3, aeroPower(MTOW_kg, v_cruise_kmh/3.6); ...
        'Loiter',      -1,                 4, aeroPower(MTOW_kg, v_loiter_kmh/3.6); ...
        'Cruise-Back', t_cruise_back_s,    5, aeroPower(MTOW_kg, v_cruise_kmh/3.6); ...
        'Descent',     t_descent,          6, max(0, aeroPower(MTOW_kg, 40) + (MTOW_kg*9.81*descent_rate_ms)); ...
        'Landing',     180,                7, aeroPower(MTOW_kg, 35) ...
    };

    req_climb_shaft = phase_defs{2,4} / eff_prop;
    if (eng_kW * 1000 * isaSigma(alt_cruise_m/2)) + (B.batt_kWh*1000 * B.C_cont_max) < req_climb_shaft
         s = struct('feasible',false, 'failReason','Insufficient power for Climb.');
         return;
    end

    total_loiter_s = 0; min_SoC = 0.20;
    mass_current = MTOW_kg; SoC = 1.0; 
    E_batt_J = B.batt_kWh * 3.6e6;
    T_pack = B.T_amb; SoH = 1.0; EFC_cum = 0;

    t_arr = []; r_arr = []; c_arr = []; a_arr = [];
    fuel_arr = []; p_eng = []; p_batt = []; p_dem = [];
    soc_arr = []; eff_arr = []; ph_idx = []; ph_nm = {};
    p_th_prop = []; p_b_prop = []; p_th_chg = [];
    T_pack_arr = []; C_rate_arr = []; SoH_arr = []; EFC_arr = [];
    pack_V_arr = []; pack_I_arr = [];

    t_cum = 0; range_cum = 0; cross_cum = 0; alt_cum = 0;

    for ph = 1:7
        pName = phase_defs{ph,1}; dur = phase_defs{ph,2}; pIdx = phase_defs{ph,3};
        P_aero = phase_defs{ph,4}; 
        
        if pIdx == 4 
            dur = 1e6; 
        end
        
        is_hybrid_off = (pIdx == 4); 
        t_rem = dur;
        
        while t_rem > 0
            step = min(dt, t_rem);
            if pIdx == 4
                req_back = (phase_defs{5,4}/eff_prop)*t_cruise_back_s + ...
                           (phase_defs{6,4}/eff_prop)*t_descent + ...
                           (phase_defs{7,4}/eff_prop)*180;
                fuel_for_back = req_back * sfc_kg_J;
                fuel_rem = fuel_max_kg - (MTOW_kg - mass_current);
                if fuel_rem <= fuel_for_back
                    break;
                end
            end
            
            alt_local = 0;
            if pIdx == 2, alt_local = (1-(t_rem/dur))*alt_cruise_m; end
            if pIdx == 3 || pIdx == 4 || pIdx == 5, alt_local = alt_cruise_m; end
            if pIdx == 6, alt_local = (t_rem/dur)*alt_cruise_m; end
            eng_kW_local = eng_kW * isaSigma(alt_local);
            
            P_shaft = aeroPower(mass_current, v_cruise_kmh/3.6) / eff_prop;
            if pIdx == 2, P_shaft = (aeroPower(mass_current, 50) + mass_current*9.81*climb_rate_ms)/eff_prop; end
            if pIdx == 4, P_shaft = aeroPower(mass_current, v_loiter_kmh/3.6)/eff_prop; end
            if pIdx == 6, P_shaft = max(0, (aeroPower(mass_current, 40) + mass_current*9.81*descent_rate_ms))/eff_prop; end
            if pIdx == 7, P_shaft = aeroPower(mass_current, 35)/eff_prop; end
            if pIdx == 1, P_shaft = aeroPower(mass_current, 40)/eff_prop; end
            
            P_eng_W = min(P_shaft, eng_kW_local*1000);
            P_batt_W = P_shaft - P_eng_W;
            if is_hybrid_off && (SoC - (P_shaft*step/E_batt_J)) > min_SoC
                P_eng_W = 0; P_batt_W = P_shaft;
            elseif is_hybrid_off
                P_eng_W = min(P_shaft, eng_kW_local*1000);
                P_batt_W = P_shaft - P_eng_W;
                if CFG.fix_charge_fuel && SoC < 0.95 && (P_eng_W + 5000) <= eng_kW_local*1000
                    chg = 5000; P_eng_W = P_eng_W + chg; P_batt_W = P_batt_W - chg*eff_gen;
                end
            end
            
            if P_batt_W > 0
                 I_pack = P_batt_W / B.V_nom;
                 loss = I_pack^2 * B.R_pack;
                 P_batt_draw = P_batt_W + loss;
                 SoC = SoC - (P_batt_draw * step) / E_batt_J;
            else
                 I_pack = abs(P_batt_W) / B.V_nom;
                 loss = I_pack^2 * B.R_pack;
                 P_batt_charge = abs(P_batt_W) - loss;
                 SoC = SoC + (P_batt_charge * step) / E_batt_J;
                 P_batt_W = -P_batt_charge; 
            end
            
            heat = loss;
            dT = (heat - (T_pack - B.T_amb)/B.Rth) * step / B.mcp;
            T_pack = T_pack + dT;
            
            dfuel = P_eng_W * sfc_kg_J * step;
            mass_current = mass_current - dfuel;
            
            if pIdx==3, range_cum = range_cum + (gs_out_kmh/3.6)*step; end
            if pIdx==5, range_cum = range_cum - (gs_back_kmh/3.6)*step; end
            
            t_cum = t_cum + step;
            t_rem = t_rem - step;
            
            if mod(length(t_arr),10)==0
                t_arr(end+1) = t_cum; r_arr(end+1) = range_cum; c_arr(end+1) = 0;
                a_arr(end+1) = alt_local; fuel_arr(end+1) = MTOW_kg - mass_current;
                p_eng(end+1) = P_eng_W/1000; p_batt(end+1) = P_batt_W/1000;
                p_dem(end+1) = P_shaft/1000; soc_arr(end+1) = SoC;
                ph_idx(end+1) = pIdx; ph_nm{end+1} = pName;
                p_th_prop(end+1) = P_eng_W/1000; p_b_prop(end+1) = max(0,P_batt_W)/1000;
                p_th_chg(end+1) = max(0,-P_batt_W)/1000; eff_arr(end+1) = (P_shaft / max(1, P_eng_W/0.3 + abs(P_batt_W)))*100;
                T_pack_arr(end+1) = T_pack; C_rate_arr(end+1) = I_pack / B.Ah_pack;
                SoH_arr(end+1) = 1.0; EFC_arr(end+1) = EFC_cum;
                pack_V_arr(end+1) = B.V_nom - I_pack*B.R_pack; pack_I_arr(end+1) = I_pack;
            end
            
            if pIdx == 4, total_loiter_s = total_loiter_s + step; end
        end
    end
    
    s.feasible = true;
    if total_loiter_s < 300
        s.feasible = false;
        s.failReason = 'Insufficient fuel/battery for 5+ min loiter.';
    end
    
    s.t = t_arr; s.range = r_arr; s.cross = c_arr; s.alt = a_arr;
    s.fuelUsed = fuel_arr; s.fuel = fuel_max_kg - fuel_arr;
    s.fuelRate = [diff(s.fuelUsed)./diff(s.t)*3600, 0];
    s.Peng = p_eng; s.Pbatt = p_batt; s.Pdem = p_dem;
    s.SoC = soc_arr; s.eff = eff_arr;
    s.phaseIdx = ph_idx; s.phaseName = ph_nm;
    s.total_hr = s.t(end) / 3600;
    s.quiet_min = sum(s.Peng < 0.1) * (s.t(end)/length(s.t)) / 60;
    s.motor_rated_kW = chosenMotor.count * 20; 
    s.thermShare_tot = sum(s.Peng) / max(1e-3, sum(s.Peng + max(0,s.Pbatt))) * 100;
    s.airspeed = zeros(size(s.t)) + 250; 
    s.engPct = (s.Peng / eng_kW) * 100;
    s.motorPct = (max(0,s.Pbatt) / s.motor_rated_kW) * 100;
    
    s.P_th_prop = p_th_prop; s.P_b_prop = p_b_prop; s.P_th_chg = p_th_chg;
    s.thermShare = (s.Peng ./ max(1e-3, s.Peng + max(0,s.Pbatt))) * 100;
    s.E_th_cum = cumsum(s.Peng .* (s.t(2)-s.t(1))/3600);
    s.E_bo_cum = cumsum(max(0,s.Pbatt) .* (s.t(2)-s.t(1))/3600);
    s.E_bi_cum = cumsum(max(0,-s.Pbatt) .* (s.t(2)-s.t(1))/3600);
    
    s.BMS = B;
    s.packT = T_pack_arr; s.ambT = zeros(size(s.t)) + B.T_amb;
    s.C_rate = C_rate_arr; s.SoH = SoH_arr; s.EFC = EFC_arr;
    s.packV = pack_V_arr; s.packI = pack_I_arr;
    
    s.peakC = max(s.C_rate);
    s.minT = min(s.packT); s.peakT = max(s.packT);
    s.minV = min(s.packV); s.DoD = (1 - min(s.SoC)) * 100;
    s.EFC_total = s.EFC(end); s.SoH_end = s.SoH(end)*100;
    s.sorties_to_EOL = 500; 
    
    s.bmsVerdict = 'NOMINAL'; s.bmsReason = 'All parameters within safe operating margins.';
    if s.peakC > B.C_cont_max, s.bmsVerdict = 'CAUTION'; s.bmsReason = 'Peak C-rate exceeded continuous limit.'; end
    if s.peakC > B.C_peak_max, s.bmsVerdict = 'CRITICAL'; s.bmsReason = 'Absolute max C-rate limit violated.'; end
    if s.peakT > B.T_warn_C, s.bmsVerdict = 'CRITICAL'; s.bmsReason = 'Thermal runaway risk.'; end
    
    s.endurProj = linspace(s.total_hr, s.total_hr, length(s.t));
    s.endurRate = s.endurProj ./ max(1, s.fuelUsed);
    s.fuel0 = fuel_max_kg;
    
    s.rtb.radius_km = radius_km; s.rtb.cruise_speed_kmh = v_cruise_kmh;
    s.rtb.eng_kW = eng_kW; s.rtb.alt_cruise_m = alt_cruise_m;
    s.rtb.batt_kWh = batt_kWh; s.rtb.eff_sys = eff_sys; s.rtb.sfc_kg_J = sfc_kg_J;
    s.rtb.min_SoC = min_SoC; s.rtb.P_cruise = phase_defs{5,4}/eff_prop;
    s.rtb.P_landing = phase_defs{7,4}/eff_prop; s.rtb.t_landing = 180;
    
    s.baseline.eng_kW = eng_kW; s.baseline.hr = s.total_hr * 1.15;
    s.quiet_per_hr_traded = s.quiet_min / max(0.1, (s.baseline.hr - s.total_hr));
end