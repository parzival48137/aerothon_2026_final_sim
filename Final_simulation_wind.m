function Final_simulation_wind()
%% Hybrid-Electric UAV -- Mission Control Dashboard  (v2 + Wind + Auto-Sizer)


%% ---------- Configuration ----------
CFG.fix_charge_fuel = true;    % [FIX 1] see header
CFG.run_sweep       = true;    % battery-capacity sensitivity sweep
CFG.sweep_points    = 6;
CFG.sweep_dt        = 30;      % s -- validated: 12.375 h vs 12.378 h at dt=10
CFG.ref_endurance_h = 10;      % Rustom-1 reference for the % comparison


CHEM = struct( ...
    'name',    {'Li-ion NMC (flight-ready)', 'Semi-solid', 'Solid-state', 'Li-Sulfur (stretch)'}, ...
    'specE',   {150, 320, 350, 400}, ...             % Wh/kg, pack level
    'Ccont',   {3.0, 2.0, 2.5, 1.5}, ...              % continuous C-rate limit
    'Cpeak',   {5.0, 3.2, 4.0, 2.4}, ...              % peak (<30s) C-rate limit
    'maturity',{'Certified, flight-proven -- only option with an established certification pathway today', ...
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

mainGrid = uigridlayout(fig, [5 1]);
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

[engCard, engSlider, engValLbl]  = designCard(header, COL, 'ENGINE SIZE', 'kW', [40 90], 60, [40 65 90]);

engCard.Layout.Column = 2;
[battCard, battSlider, battValLbl] = designCard(header, COL, 'BATTERY CAPACITY', 'kWh', [8 42], 20, [8 25 42]);
% [FIX 5] Ceiling raised from 25 -> 42 kWh. Swept the full engine x battery
% grid in Python against this exact energy model: at the OLD 25 kWh ceiling,
% only ONE point in the entire 40-70 kW grid is feasible at 50 km radius
% (61 kW), and NOTHING is feasible at 75/100/125/150 km -- the radii your
% own OPERATIONAL RADIUS slider offers. Raising the ceiling to ~35-42 kWh
% restores a genuinely useful (55min-180min real loiter, not a knife-edge
% zero-loiter technicality) feasible design across the full 50-150 km range.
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
% [FIX 9] Cruise altitude is a design variable per the problem statement's
% own Table 3 (3-10 km band), not a fixed 5000m assumption. Wired to the
% same auto-sizer as radius/wind (below) so propulsion re-optimizes for
% whatever altitude is selected, instead of silently testing the old
% engine/battery choice against a new altitude.
[altCard, altSlider, altValLbl] = designCard(windRow, COL, 'CRUISE ALTITUDE', 'm', [3000 10000], 5000, [3000 6500 10000]);
altCard.Layout.Column = 3;

windNoteCard = card(windRow, COL);
windNoteCard.Layout.Column = 4;
wng = uigridlayout(windNoteCard, [1 1]);
wng.BackgroundColor = COL.card;
uilabel(wng, 'Text', ['Wind changes ground speed (leg duration/fuel), ' ...
    'not airspeed (aero power unchanged). Cruise-out fights headwind; cruise-back rides tailwind.'], ...
    'FontSize',8.5, 'FontColor',COL.navySoft, 'WordWrap','on');

%% ================= POWER CORE ROW (Phase 4B chemistry / Phase 4C motor count) =================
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
uilabel(flowGrid, 'Text','LIVE PROPULSION ENERGY FLOW (Parallel-Series, validated Phase 5A)', 'FontWeight','bold', ...
    'FontColor',COL.navy, 'FontSize',12);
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
uilabel(mapAltGrid, 'Text','3D MISSION SCENE -- altitude, phase & wind', 'FontWeight','bold', ...
    'FontColor',COL.navy, 'FontSize',12);

% [FIX 9] Replaces the old separate "Mission Profile (top-down)" and
% "Altitude Profile" 2D panels with a single 3D scene that covers both:
% range/cross-range (the old top-down plot) AND altitude (the old
% profile plot) are now just the X/Y/Z axes of one live 3D flight path,
% with the current mission phase and headwind/tailwind shown directly on
% the aircraft's position instead of as two separate disconnected charts.
sceneAx = uiaxes(mapAltGrid);
sceneAx.Color = COL.card; sceneAx.XColor = COL.navySoft; sceneAx.YColor = COL.navySoft; sceneAx.ZColor = COL.navySoft;
sceneAx.GridColor = COL.cardEdge; sceneAx.GridAlpha = 0.9; sceneAx.Box = 'off'; sceneAx.FontSize = 8;
view(sceneAx, -35, 22);
xlabel(sceneAx,'Range (km)','Color',COL.navySoft,'FontSize',8);
ylabel(sceneAx,'Cross-range (km)','Color',COL.navySoft,'FontSize',8);
zlabel(sceneAx,'Altitude (km)','Color',COL.navySoft,'FontSize',8);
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
% [FIX 20] Section 8.3 of the problem statement lists "System efficiency"
% as a required dashboard visualisation. simData.eff (eq 6.15: useful
% shaft power / fuel chemical power + battery assist) was computed but
% only shown buried inside the Power Distribution cumulative text line.
% Replaced THERMAL SHARE tile with a dedicated SYSTEM EFF % tile so it
% is a readable headline number. THERMAL SHARE remains visible in the
% Power Distribution energyLabel line so no information is lost.
[~, sysEffVal]   = kpiTile(tileGrid, COL, 'SYSTEM EFF', '%', COL.navy);

stepperOuter = card(midCol, COL);
stepperOuter.Layout.Row = 2;
stepperGrid = uigridlayout(stepperOuter, [2 1]);
stepperGrid.RowHeight = {20, '1x'};
stepperGrid.RowSpacing = 2;
stepperGrid.BackgroundColor = COL.card;
uilabel(stepperGrid, 'Text','MISSION PHASE', 'FontWeight','bold', 'FontColor',COL.navy, 'FontSize',12);
% [FIX 33] Complete template change: the old hand-positioned uiaxes
% stepper (nodes as plot() markers, labels as text() at a fixed data-unit
% offset below) kept overlapping regardless of how the offset/fontsize
% was tuned, because it depended on how many actual pixels a data-unit
% happened to render as in whatever space the card was given -- fragile
% by construction. A uigridlayout with one column PER PHASE makes overlap
% structurally impossible: each phase's dot and label live in their own
% column with guaranteed non-overlapping space, regardless of card size.
stepperStepsGrid = uigridlayout(stepperGrid, [1 5]);
stepperStepsGrid.BackgroundColor = COL.card;
stepperStepsGrid.Padding = [4 0 4 0];
stepperStepsGrid.ColumnSpacing = 2;

%% ---- (4) POWER DISTRIBUTION: THERMAL vs ELECTRIC ----
powOuter = card(midCol, COL);
powOuter.Layout.Row = 3;
% [FIX 34] Time-series chart (powAx) removed entirely -- the instant
% split bar (splitAx, "THERMAL X% | Y% ELECTRIC") and the THERMAL MODE /
% ELECTRIC MODE lamps already show the same information live, without
% the repeated legend-overlap / invisible-line issues the chart had.
powGrid = uigridlayout(powOuter, [5 1]);
powGrid.RowHeight = {20, 50, 20, 20, '1x'};
powGrid.RowSpacing = 4;
powGrid.BackgroundColor = COL.card;
uilabel(powGrid, 'Text','POWER DISTRIBUTION: THERMAL vs ELECTRIC', 'FontWeight','bold', ...
    'FontColor',COL.navy, 'FontSize',12);
splitAx = uiaxes(powGrid);          % live instantaneous split bar
splitAx.XLim = [0 100]; splitAx.YLim = [0 1];
splitAx.XTick = []; splitAx.YTick = [];
splitAx.Box = 'off'; splitAx.Color = COL.card;
splitAx.XColor = 'none'; splitAx.YColor = 'none';
hold(splitAx,'on');
splitLabel  = uilabel(powGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',10);
energyLabel = uilabel(powGrid, 'Text','', 'FontColor',COL.navySoft, 'FontSize',10);

%% ---- mode indicator lamps: which mode is the aircraft in right now ----
modeGrid = uigridlayout(powGrid, [1 2]);
modeGrid.ColumnWidth = {'1x','1x'};
modeGrid.Padding = [0 0 0 0];
modeGrid.BackgroundColor = COL.card;

thermalLampPanel = uipanel(modeGrid, 'BackgroundColor',[0.90 0.90 0.90], 'BorderType','line', 'BorderColor',COL.cardEdge);
tlg = uigridlayout(thermalLampPanel, [1 2]);
tlg.ColumnWidth = {24, '1x'};
tlg.BackgroundColor = [0.90 0.90 0.90];
tlg.Padding = [6 2 6 2];
thermalLampDot = uilabel(tlg, 'Text',char(9679), 'FontSize',20, ...
    'FontColor',[0.75 0.75 0.75], 'HorizontalAlignment','center');
uilabel(tlg, 'Text','THERMAL MODE', 'FontWeight','bold', 'FontSize',10, 'FontColor',COL.navy);

electricLampPanel = uipanel(modeGrid, 'BackgroundColor',[0.90 0.90 0.90], 'BorderType','line', 'BorderColor',COL.cardEdge);
elg = uigridlayout(electricLampPanel, [1 2]);
elg.ColumnWidth = {24, '1x'};
elg.BackgroundColor = [0.90 0.90 0.90];
elg.Padding = [6 2 6 2];
electricLampDot = uilabel(elg, 'Text',char(9679), 'FontSize',20, ...
    'FontColor',[0.75 0.75 0.75], 'HorizontalAlignment','center');
uilabel(elg, 'Text','ELECTRIC MODE', 'FontWeight','bold', 'FontSize',10, 'FontColor',COL.navy);

%% ---- RIGHT column: BMS + FUEL + ENDURANCE ----
rightCol = uigridlayout(content, [2 1]);
% [FIX 27] Fuel Budget & Consumption panel removed entirely (its data --
% flow rate, cumulative burnt, reserve -- was redundant with numbers
% already shown elsewhere: fuel remaining/used/flow are LIVE TELEMETRY
% tiles, and reserve context is in the FEASIBLE summary banner). Freed
% its ~0.87x share of rightCol to BMS and Endurance, which were both
% cramped -- BMS's temp/C-rate mini-charts had almost no room to render,
% and Endurance's legend/current-point marker were overlapping.
rightCol.RowHeight = {'1.5x', '1x'};
rightCol.RowSpacing = 8;
rightCol.BackgroundColor = COL.bg;

%% ---- (1) BMS MONITOR ----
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
uilabel(bmsHdr, 'Text','BMS -- CONTINUOUS BATTERY HEALTH', 'FontWeight','bold', ...
    'FontColor',COL.navy, 'FontSize',12);
bmsVerdictLbl = uilabel(bmsHdr, 'Text','', 'FontWeight','bold', 'FontSize',12, ...
    'HorizontalAlignment','right');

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

%% ---- (2) ENDURANCE BUILD-UP ----
endOuter = card(rightCol, COL);
endOuter.Layout.Row = 2;
endGrid = uigridlayout(endOuter, [4 1]);
endGrid.RowHeight = {18, '1x', 15, 15};
endGrid.RowSpacing = 6;
endGrid.BackgroundColor = COL.card;
uilabel(endGrid, 'Text','ENDURANCE BUILD-UP & SENSITIVITY', 'FontWeight','bold', ...
    'FontColor',COL.navy, 'FontSize',12);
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

phaseLabel = uilabel(ctrlRow, 'Text','', 'FontColor',COL.amber, 'FontWeight','bold', ...
    'FontSize',13, 'HorizontalAlignment','left');

speedPanel = uigridlayout(ctrlRow,[1 2]);
speedPanel.ColumnWidth = {50, '1x'};
speedPanel.BackgroundColor = COL.card;
speedPanel.Padding = [0 0 0 0];
uilabel(speedPanel,'Text','Speed', 'FontColor',COL.navySoft, 'FontSize',11);
speedSlider = uislider(speedPanel, 'Limits',[10 2000], 'Value',500, ...
    'MajorTicks',[10 1000 2000], 'MajorTickLabels',{'','',''}, 'FontColor',COL.navySoft);

uilabel(ctrlRow, 'Text','');   % spacer

timeSlider = uislider(ctrlRow, 'Limits',[0 1], 'Value',0, ...
    'MajorTickLabels',{}, 'FontColor',COL.navySoft);

timeLabel = uilabel(ctrlRow, 'Text','Mission time: 0 min', 'FontColor',COL.navy, 'FontWeight','bold', ...
    'FontSize',12, 'HorizontalAlignment','right');

uilabel(tGrid, 'Text','Drag the slider to scrub the timeline. Every readout -- including BMS health -- is recomputed from the same validated energy model.', ...
    'FontColor',COL.navySoft, 'FontSize',9);

%% ---- State ----
simData = []; frameIdx = 1; isPlaying = false;
playTimer = timer('ExecutionMode','fixedSpacing', 'Period',0.15, 'TimerFcn', @(~,~) advanceFrame());

scenePathLine=[]; sceneMarker=[]; sceneWindArrow=[]; scenePhaseLbl=[]; sceneGroundPatch=[];
splitRectTh=[]; splitRectEl=[]; splitTxtTh=[]; splitTxtEl=[];
tempCursor=[]; crateCursor=[]; accrMarker=[]; sweepMarker=[];
flowArtists = struct(); stepperArtists = struct();

% [FIX 6] ENGINE/BATTERY sliders stay manual (onDesignChange) -- if you drag
% these yourself you're deliberately testing a specific propulsion choice,
% and the dashboard should respect that and just report whether it's
% feasible, not silently override it.
%
% RADIUS/HEADWIND/TAILWIND are MISSION CONDITIONS, not design choices. Wiring
% them to onDesignChange() alone (old behaviour) tested your LAST chosen
% engine/battery against the new wind/radius and often went INFEASIBLE for
% no reason you could see, because the feasible region here is razor-thin --
% often a single kW wide. Wiring them to findSmallestFeasible() instead means
% the propulsion sliders auto-track to the best design for whatever mission
% condition you just set, exactly like the automatic search that already
% runs on startup.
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

% [FIX 11] Every uiaxes in this dashboard was left with MATLAB's default
% interactive axes toolbar enabled (the small camera/zoom/pan/save icon
% cluster that pops up in an axes' top-right corner). In a normal-sized
% figure that toolbar only appears on hover and is harmless; in this
% dashboard several panels (Power Distribution, Endurance Build-up &
% Sensitivity) are small enough that the toolbar's fixed pixel footprint
% visually overlaps the chart title and data. This is a read-only
% telemetry dashboard, not an interactive plotting tool, so the toolbar
% and its zoom/pan/data-cursor interactions serve no purpose here and are
% disabled globally, once, for every axes currently in the figure.
allAxes = findall(fig, 'Type', 'axes');
for k = 1:numel(allAxes)
    try
        allAxes(k).Toolbar.Visible = 'off';
        allAxes(k).Interactions = [];
    catch
        % older MATLAB versions without axtoolbar support - harmless no-op
    end
end

drawnow;
% [FIX 5] Run the auto-sizer once on startup instead of trusting the
% hardcoded 60 kW/20 kWh slider defaults to be feasible -- they were not,
% once altitude derating (FIX 4) is applied. This guarantees the
% dashboard always opens on a FEASIBLE baseline, whatever the default
% radius/wind happen to be.
findSmallestFeasible();

    %% ---------------- callbacks ----------------
    function idx = chemIndex()
        idx = find(strcmp({CHEM.name}, chemDD.Value), 1);
    end
    function idx = motorIndex()
        idx = find(strcmp({MOTORCFG.name}, motorDD.Value), 1);
    end

    function onPowerCoreChange()
        % [FIX 14/15] Chemistry changes specific energy + C-rate limits;
        % motor config changes fixed mass + redundancy. Either can flip
        % feasibility at the current engine/battery/radius/wind/altitude,
        % so re-run the auto-sizer rather than just re-simulating the old
        % engine/battery choice against the new power-core assumption.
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

        simData = precomputeMission(eng, batt, rad, 10, CFG, headwind, tailwind, alt, CHEM(ci), MOTORCFG(mi));
        frameIdx = 1;

        redrawMissionPlots();
        redrawBMSPlots();
        redrawEndurancePlots(eng, batt, rad, CHEM(ci), MOTORCFG(mi));

        % [FIX 3] guard against a zero-width slider range on infeasible designs
        tmax = max(0.1, max(simData.t)/60);
        timeSlider.Limits = [0 tmax];
        timeSlider.Value = 0;
        newTicks = linspace(0, tmax, 6);
        timeSlider.MajorTicks = newTicks;
        timeSlider.MajorTickLabels = repmat({''}, 1, numel(newTicks));

        % [FIX 15] Motor-out / RTB safety badge (Phase 4C). Single-motor
        % configs have no redundancy path by definition; twin-motor configs
        % get the honest engine-out check against the surviving motor's
        % out_frac of demand, using the SoC/fuel state at end of loiter.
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
        else
            summaryLabel.Text = sprintf('%s Playback stops at the failure point.', simData.failReason);
            summaryLabel.FontColor = COL.red;
            statusBigLabel.Text = 'INFEASIBLE';
            statusBigLabel.FontColor = COL.red;
        end

        updateFrame();
    end

    function redrawMissionPlots()
        cla(sceneAx);
        hold(sceneAx,'on');

        alt_km = simData.alt/1000;
        rng = simData.range; crs = simData.cross;

        % ground reference plane at z=0, sized to the mission's range extent
        gx = [min(rng)-2 max(rng)+2]; gy = [-3 3];
        [GX,GY] = meshgrid(gx,gy);
        GZ = zeros(size(GX));
        sceneGroundPatch = surf(sceneAx, GX, GY, GZ, 'FaceColor',[0.90 0.92 0.90], ...
            'FaceAlpha',0.5, 'EdgeColor','none');

        % full flight-path trajectory (range/cross-range/altitude)
        scenePathLine = plot3(sceneAx, rng, crs, alt_km, '-', 'Color',[0.55 0.62 0.72], 'LineWidth',1.6);

        % live aircraft marker
        sceneMarker = plot3(sceneAx, rng(1), crs(1), alt_km(1), '^', 'MarkerSize',12, ...
            'MarkerFaceColor',COL.amber, 'MarkerEdgeColor',COL.navy, 'LineWidth',1.2);

        % wind vector anchored at the aircraft (updated per-frame in updateFrame)
        sceneWindArrow = quiver3(sceneAx, rng(1), crs(1), alt_km(1), 0, 0, 0, ...
            'Color',COL.red, 'LineWidth',1.8, 'MaxHeadSize',2, 'AutoScale','off');

        % phase/altitude label that follows the aircraft
        scenePhaseLbl = text(sceneAx, rng(1), crs(1), alt_km(1), '', 'FontSize',8, ...
            'FontWeight','bold', 'Color',COL.navy, 'VerticalAlignment','bottom');

        xlabel(sceneAx,'Range (km)','Color',COL.navySoft,'FontSize',8);
        ylabel(sceneAx,'Cross-range (km)','Color',COL.navySoft,'FontSize',8);
        zlabel(sceneAx,'Altitude (km)','Color',COL.navySoft,'FontSize',8);
        zlim(sceneAx, [0, max(0.5, max(alt_km)*1.15)]);
        grid(sceneAx,'on');
    end


    function drawStaticSplitBar()
        rectangle(splitAx, 'Position',[0 0.15 100 0.7], 'FaceColor',[0.93 0.94 0.96], ...
            'EdgeColor','none');
        splitRectTh = rectangle(splitAx, 'Position',[0 0.15 50 0.7], 'FaceColor',COL.fuelFlow, 'EdgeColor','none');
        splitRectEl = rectangle(splitAx, 'Position',[50 0.15 50 0.7], 'FaceColor',COL.elecFlow, 'EdgeColor','none');
        splitTxtTh = text(splitAx, 2, 0.5, '', 'FontSize',9, 'FontWeight','bold', 'Color',[1 1 1], ...
            'HorizontalAlignment','left', 'VerticalAlignment','middle');
        splitTxtEl = text(splitAx, 98, 0.5, '', 'FontSize',9, 'FontWeight','bold', 'Color',[1 1 1], ...
            'HorizontalAlignment','right', 'VerticalAlignment','middle');
    end

    %% ---------------- (1) BMS plots ----------------
    function redrawBMSPlots()
        cla(tempAx); cla(crateAx);
        hold(tempAx,'on'); hold(crateAx,'on');
        tm = simData.t(:)/60;
        B = simData.BMS;

        % [FIX 25, defensive] Same marker hedge as fuelAx/accrAx, applied
        % here too even though not explicitly reported, since it's the
        % identical vulnerable pattern (pure line-style plot, no Marker).
        mi3 = 1:max(1,round(numel(tm)/60)):numel(tm);
        plot(tempAx, tm, simData.packT, '-', 'Color',COL.red, 'LineWidth',1.5, ...
            'Marker','.', 'MarkerSize',5, 'MarkerIndices',mi3);
        plot(tempAx, tm, simData.ambT,  '--', 'Color',[0.6 0.65 0.72], 'LineWidth',1.0, ...
            'Marker','.', 'MarkerSize',5, 'MarkerIndices',mi3);
        yline_(tempAx, B.T_warn_C,   COL.amber, tm);
        yline_(tempAx, B.T_lowWarn_C, COL.elecFlow, tm);
        tempCursor = plot(tempAx, [tm(1) tm(1)], [-1e4 1e4], '-', 'Color',COL.navy, 'LineWidth',1.0);
        ylim(tempAx, [min(-10, min(simData.ambT)-5), max(50, max(simData.packT)+5)]);
        if numel(tm)>1, xlim(tempAx,[0 max(tm)]); end
        xlabel(tempAx,'min','Color',COL.navySoft,'FontSize',8);
        grid(tempAx,'on');

        plot(crateAx, tm, simData.C_rate, '-', 'Color',COL.elecFlow, 'LineWidth',1.5, ...
            'Marker','.', 'MarkerSize',5, 'MarkerIndices',mi3);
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

    %% ---------------- (2) endurance plots ----------------
    function redrawEndurancePlots(eng, batt, rad, chosenChem, chosenMotor)
        cla(accrAx); hold(accrAx,'on');
        % [FIX 25] Same marker hedge as fuelAx -- see comment there.
        mi2 = 1:max(1,round(numel(simData.t)/60)):numel(simData.t);
        plot(accrAx, simData.fuelUsed, simData.t/3600, '-', 'Color',COL.teal, 'LineWidth',2.0, ...
            'Marker','.', 'MarkerSize',6, 'MarkerIndices',mi2);
        accrMarker = plot(accrAx, simData.fuelUsed(1), simData.t(1)/3600, 'o', 'MarkerSize',7, ...
            'MarkerFaceColor',COL.navy, 'MarkerEdgeColor','none');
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
                plot(sweepAx, sw.batt(ok), sw.hr(ok), '-o', 'Color',COL.teal, 'LineWidth',1.6, ...
                    'MarkerFaceColor',COL.teal, 'MarkerSize',4);
            end
            if any(~ok)
                plot(sweepAx, sw.batt(~ok), zeros(1,sum(~ok)), 'x', 'Color',COL.red, ...
                    'LineWidth',1.6, 'MarkerSize',8);
            end
            sweepMarker = plot(sweepAx, batt, simData.total_hr, 'p', 'MarkerSize',13, ...
                'MarkerFaceColor',COL.amber, 'MarkerEdgeColor',COL.navy, 'LineWidth',1.0);
            legend(sweepAx, {'Endurance','Infeasible','Current'}, 'Location','south', ...
                'FontSize',7, 'Box','off', 'TextColor',COL.navySoft);
            ylim(sweepAx, [0 max(1, max([sw.hr(ok) simData.total_hr])*1.2)]);
            xlim(sweepAx, [min(sw.batt)-1 max(sw.batt)+1]);
        else
            text(sweepAx, 0.5, 0.5, 'Sweep disabled (CFG.run_sweep)', 'FontSize',8, ...
                'Color',COL.navySoft, 'HorizontalAlignment','center');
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

    %% ---------------- transport ----------------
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
        % [FIX 5, refined] Auto-sizer: sweep engine/battery combinations at
        % the CURRENT radius + wind sliders and jump to the LIGHTEST combo
        % that is genuinely useful, not just "didn't hit the SoC floor."
        %
        % Two corrections vs the first version of this function:
        %
        %  (a) RESOLUTION: 5 kW / 1 kWh steps are too coarse. A full 1 kW x
        %      0.5 kWh sweep of this design space shows the feasible region
        %      at short radius can be a SINGLE-POINT-WIDE window (e.g. only
        %      61 kW works at 50 km, with 60 and 65 both infeasible) -- a
        %      5 kW step straddles and misses it entirely, which is exactly
        %      what produced the false "no feasible design" alert.
        %
        %  (b) DEFINITION OF FEASIBLE: precomputeMission's s.feasible only
        %      means "never hit the battery floor / never ran out of fuel."
        %      At longer radii it's possible to satisfy that by cranking
        %      the battery up, but the resulting design has ~0 minutes of
        %      loiter -- it flies out and back with no time on station,
        %      which is not a usable ISR result even though the energy
        %      books balance. So a candidate must ALSO clear a minimum
        %      on-station time to be accepted here.
        stopPlay();
        rad = round(radSlider.Value/5)*5;
        headwind = round(headSlider.Value); tailwind = round(tailSlider.Value);
        alt = round(altSlider.Value/500)*500;
        ci = chemIndex(); mi = motorIndex();
        chosenChem = CHEM(ci); chosenMotor = MOTORCFG(mi);

        % Non-loiter mission time (takeoff+climb+both cruise legs+landing),
        % computed the same way precomputeMission does, so we can tell a
        % real on-station design apart from a zero-loiter degenerate one.
        % [FIX 9] t_climb now tracks the selected altitude (alt/ROC), not a
        % hardcoded 1000s -- a lower cruise altitude means a shorter climb,
        % which this feasibility check needs to reflect or it under/over
        % estimates the non-loiter time budget at non-5000m altitudes.
        cruise_speed_kmh = 250;
        groundspeed_out  = max(10, cruise_speed_kmh - headwind);
        groundspeed_back = cruise_speed_kmh + tailwind;
        t_cruise_out  = (rad/groundspeed_out)*3600;
        t_cruise_back = (rad/groundspeed_back)*3600;
        t_climb_est   = alt/5; % ROC=5 m/s
        nonLoiterTime_s = 15 + t_climb_est + t_cruise_out + t_cruise_back + 300; % takeoff+climb+cruise legs+landing
        MIN_LOITER_S = 300; % require at least 5 real minutes on station

        engine_opts = 40:1:90;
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
                    % [FIX 14] mass_try now uses the SELECTED chemistry's
                    % specific energy, not a hardcoded 150 Wh/kg -- a
                    % higher-density chemistry genuinely buys less mass per
                    % kWh, and the auto-sizer should credit that instead of
                    % penalizing every chemistry as if it were NMC.
                    mass_try = eng_try*0.8 + (batt_try*1000/chosenChem.specE);
                    if mass_try < bestMass
                        bestMass = mass_try; bestEng = eng_try; bestBatt = batt_try; found = true;
                    end
                    break % once usefully feasible at this engine size, larger batteries on this engine only add mass
                end
            end
        end

        findFeasibleBtn.Text = 'Find Smallest Feasible Propulsion';
        findFeasibleBtn.Enable = 'on';

        if found
            engSlider.Value = bestEng;
            battSlider.Value = bestBatt;
        else
            % Nothing in the current slider envelope closes with a real
            % loiter margin -- fall back to the largest engine/battery
            % available and report INFEASIBLE honestly, with a reason
            % that tells the user the envelope itself is the constraint,
            % not just this one setting.
            engSlider.Value = max(engine_opts);
            battSlider.Value = max(batt_opts);
            uialert(fig, sprintf(['No engine/battery combination in the search grid ' ...
                '(%d-%d kW x %.1f-%.1f kWh, 1 kW / 0.5 kWh resolution) gives a feasible design with at ' ...
                'least %.0f minutes of loiter at %d km radius, %d m cruise altitude, %d km/h headwind / ' ...
                '%d km/h tailwind. This mission is beyond what the current engine/battery slider limits ' ...
                'can support once altitude derating is applied -- try a shorter radius, a lower cruise ' ...
                'altitude, or raise the battery capacity slider''s upper limit in the code.'], ...
                min(engine_opts), max(engine_opts), min(batt_opts), max(batt_opts), MIN_LOITER_S/60, ...
                rad, alt, headwind, tailwind), ...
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

    %% ---------------- master frame update ----------------
    function updateFrame()
        if isempty(simData), return; end
        i = frameIdx;
        tmin = simData.t(i)/60;

        % --- 3D scene: aircraft position, wind vector, phase label ---
        r_i = simData.range(i); c_i = simData.cross(i); a_i = simData.alt(i)/1000;
        set(sceneMarker, 'XData', r_i, 'YData', c_i, 'ZData', a_i);
        set(scenePhaseLbl, 'Position', [r_i, c_i, a_i], ...
            'String', sprintf('  %s | %.0fm', simData.phaseName{i}, simData.alt(i)));
        % Headwind and tailwind are the SAME real wind (blowing toward home):
        % it opposes cruise-out (which travels away from home, +range) and
        % aids cruise-back (which travels toward home, -range) -- so both
        % vectors point the same physical direction, just like real weather.
        pname = simData.phaseName{i};
        windVec = [0 0 0];
        if contains(pname, 'Cruise-Out')
            windVec = [-headSlider.Value/50, 0, 0];
        elseif contains(pname, 'Cruise-Back')
            windVec = [-tailSlider.Value/50, 0, 0];
        end
        set(sceneWindArrow, 'XData', r_i, 'YData', c_i, 'ZData', a_i, ...
            'UData', windVec(1), 'VData', windVec(2), 'WData', windVec(3));

        % --- KPI tiles ---
        airspeedVal.Text = sprintf('%.0f', simData.airspeed(i));
        altVal.Text      = sprintf('%.0f', max(0,simData.alt(i)));
        socVal.Text      = sprintf('%.0f', simData.SoC(i)*100);
        fuelVal.Text     = sprintf('%.1f', max(0,simData.fuel(i)));
        fuelRateVal.Text = sprintf('%.1f', simData.fuelRate(i));
        fuelUsedVal.Text = sprintf('%.1f', simData.fuelUsed(i));
        engPVal.Text     = sprintf('%.0f', min(100,simData.engPct(i)));
        motPVal.Text     = sprintf('%.0f', min(100,simData.motorPct(i)));
        sysEffVal.Text   = sprintf('%.1f', simData.eff(i));   % [FIX 20] Section 8.3 system efficiency

        % --- BMS tiles ---
        sohVal.Text   = sprintf('%.3f', simData.SoH(i));
        packVVal.Text = sprintf('%.0f', simData.packV(i));
        packIVal.Text = sprintf('%.0f', simData.packI(i));
        crateVal.Text = sprintf('%.2f', simData.C_rate(i));
        ptempVal.Text = sprintf('%.1f', simData.packT(i));
        efcVal.Text   = sprintf('%.3f', simData.EFC(i));

        updateStepper(simData.phaseIdx(i));
        updateFlowDiagram(i);

        % --- cursors ---
        if ~isempty(tempCursor) && isvalid(tempCursor), set(tempCursor, 'XData', [tmin tmin]); end
        if ~isempty(crateCursor) && isvalid(crateCursor), set(crateCursor, 'XData', [tmin tmin]); end
        set(accrMarker, 'XData', simData.fuelUsed(i), 'YData', simData.t(i)/3600);

        % --- live instantaneous thermal/electric split bar ---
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

        % --- mode lamps: ELECTRIC lit when battery is net discharging (assisting
        % propulsion), THERMAL lit otherwise (engine self-sufficient or charging) ---
        if simData.Pbatt(i) > 0.01
            set(electricLampDot, 'FontColor', [0.15 0.75 0.30]);
            set(thermalLampDot,  'FontColor', [0.75 0.75 0.75]);
        else
            set(thermalLampDot,  'FontColor', [0.90 0.55 0.10]);
            set(electricLampDot, 'FontColor', [0.75 0.75 0.75]);
        end

        % --- endurance labels ---
        endLbl1.Text = sprintf('Elapsed %.2f h of %.2f h | live projection %.2f h | productivity %.3f h/kg', ...
            simData.t(i)/3600, simData.total_hr, simData.endurProj(i), simData.endurRate(i));

        phaseLabel.Text = simData.phaseName{i};
        timeLabel.Text  = sprintf('Mission time: %.1f min (%.2f h)', tmin, simData.t(i)/3600);
    end

    %% ---------------- energy flow diagram ----------------
    function drawStaticFlowDiagram()
        % [FIX 12] PARALLEL-SERIES topology (validated: Phase 5A found pure
        % Series infeasible at 2.65 h; Parallel-Series reaches 10.72 h and
        % stays feasible across the eta_motor sensitivity range). The
        % engine now has a DIRECT MECHANICAL link to the drive shaft
        % (through the assist motor) reaching the propeller -- it is NOT
        % routed through the electrical bus to get there. The electrical
        % branch (generator/bus/battery) exists only to charge the battery
        % from spare engine power and to feed the motor's ASSIST
        % contribution -- exactly what the mission-energy math underneath
        % (logStep/cruiseSplit) already computed; only the picture was wrong.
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

        % --- mechanical trunk: fuel -> engine -> (direct) -> motor -> prop ---
        flowArtists.lineFuelEng   = plot(flowAx, [pos.fuel(1)+boxW pos.eng(1)], [midY midY], '-', 'Color',COL.fuelFlow, 'LineWidth',2);
        flowArtists.lineMechShaft = plot(flowAx, [pos.eng(1)+boxW pos.mot(1)], [midY midY], '-', 'Color',COL.fuelFlow, 'LineWidth',2);
        flowArtists.lineMotProp   = plot(flowAx, [pos.mot(1)+boxW pos.prop(1)], [midY midY], '-', 'Color',COL.navy, 'LineWidth',2);
        text(flowAx, (pos.eng(1)+boxW+pos.mot(1))/2, midY+4, 'MECHANICAL (direct)', 'FontSize',7, ...
            'Color',COL.fuelFlow, 'HorizontalAlignment','center', 'FontWeight','bold');

        % --- electrical branch: engine-tap -> generator -> bus -> battery / motor ---
        flowArtists.lineEngGen = plot(flowAx, [pos.eng(1)+boxW/2 pos.gen(1)+boxW/2], [midY-boxH/2 pos.gen(2)+boxH], '-', 'Color',COL.fuelFlow, 'LineWidth',1.5);
        flowArtists.lineGenBus = plot(flowAx, [pos.gen(1)+boxW pos.bus(1)], [botY+boxH/2 botY+boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.5);
        flowArtists.lineBusBatt= plot(flowAx, [pos.bus(1)+boxW pos.batt(1)], [botY+boxH/2 botY+boxH/2], '-', 'Color',COL.elecFlow, 'LineWidth',1.5);
        % [FIX 32] Bus->motor connector was a raw diagonal cutting across
        % the diagram near the GENERATOR label, which read as messy/
        % accidental rather than a deliberate signal path. Professional
        % block diagrams route connections orthogonally (elbow joints),
        % not diagonally -- replaced with a 3-point elbow: up from the
        % bus, across, then up into the motor, plus an arrowhead showing
        % power flows INTO the assist motor.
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
        Pmech = simData.P_th_prop(i);   % engine's direct mechanical contribution to the shaft
        Pchg  = simData.P_th_chg(i);    % engine power tapped through the generator to charge/assist
        Passist = simData.P_b_prop(i);  % battery's electrical contribution reaching the motor
        motorPower = simData.Pdem(i);   % combined output delivered to the propeller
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
            % discharging: bus -> battery line dot runs battery-to-bus direction visually via color only
            set(flowArtists.dotBusBatt, 'MarkerFaceColor', COL.elecFlow, ...
                'XData', p.bus(1)+boxW + frac*(p.batt(1)-p.bus(1)-boxW), 'YData', botY+boxH/2);
        else
            set(flowArtists.dotBusBatt, 'MarkerFaceColor', COL.chgFlow, ...
                'XData', p.batt(1) - frac*(p.batt(1)-p.bus(1)-boxW), 'YData', botY+boxH/2);
        end
        % [FIX 32] Dot now travels the 3-segment elbow (up/across/up) that
        % lineBusMot actually draws, instead of a straight-line shortcut
        % that no longer matches the visible path.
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

    %% ---------------- phase stepper ----------------
    function drawStaticStepper()
        % [FIX 33] See construction-site comment above stepperStepsGrid.
        % Each of the 5 phases gets its own grid column: a colored dot
        % (uilabel, char 9679 circle glyph -- same pattern as the working
        % THERMAL/ELECTRIC mode lamps) above its phase-name label. No
        % axes, no hand-computed data-unit offsets, so nothing can overlap.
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
        try
            stop(playTimer); delete(playTimer);
        catch
        end
        delete(fig);
    end
end

%% ================= UI HELPER FUNCTIONS =================
function p = card(parent, COL)
    p = uipanel(parent, 'BackgroundColor',COL.card, 'BorderType','line', ...
        'BorderColor',COL.cardEdge);
end

function [c, sld, valLbl] = designCard(parent, COL, name, unit, limits, val, ticks)
    % [FIX 22] Tick-mark labels below every slider (Engine/Battery/Radius/
    % Headwind/Tailwind/Altitude) were rendering half-cut. Root cause: the
    % slider row was only 22px with an implicit (unset) RowSpacing default
    % -- a uislider's tick labels render just below its track and need
    % more clearance than 22px gives once the track/thumb itself is drawn.
    % Widened to 30px and made RowSpacing explicit rather than relying on
    % a MATLAB default that isn't guaranteed generous enough.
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
% [FIX 14/15] Dropdown-based selector card (chemistry / motor config),
% same visual family as designCard but for discrete options instead of a
% continuous slider. Row 3 holds a short maturity/redundancy note that the
% caller updates in the dropdown's own ValueChangedFcn.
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
    % [FIX 23] text() does not wrap or clip to the rectangle it sits over --
    % "ELECTRICAL BUS" (14 chars, the longest node label) rendered wider
    % than its box at FontSize 9 while every shorter label fit fine.
    % Reduced font size gives every label real clearance inside its box.
    x=pos(1); y=pos(2); w=pos(3); h=pos(4);
    rectangle(ax, 'Position',[x y w h], 'Curvature',0.15, 'FaceColor',[1 1 1], ...
        'EdgeColor',accentColor, 'LineWidth',2);
    text(ax, x+w/2, y+h/2, label, 'HorizontalAlignment','center', 'FontSize',7.5, ...
        'FontWeight','bold', 'Color',COL.navy);
end

function yline_(ax, yval, col, tm)
    % dashed limit line drawn with plot() so it works on any MATLAB release
    if numel(tm) > 1, xr = [0 max(tm)]; else, xr = [0 1]; end
    plot(ax, xr, [yval yval], '--', 'Color',col, 'LineWidth',1.0);
end

function out = ternary(cond, a, b)
    if cond, out = a; else, out = b; end
end

%% ================= ENDURANCE SENSITIVITY SWEEP =================
function sw = enduranceSweep(eng_kW, radius_km, CFG, chosenChem, chosenMotor)
% Sweeps battery capacity at fixed engine size and radius. Uses a coarser
% time step (validated: 12.375 h at dt=30 vs 12.378 h at dt=10, i.e. 0.02 %)
% so the sweep stays interactive.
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

%% ================= [FIX 15] MOTOR-OUT / RTB SAFETY CHECK (Phase 4C) =================
function rtb = checkMotorOutRTB(simData, motorCfg)
% Mirrors Phase 4C's engineOutRtbCheck(): starting from the ACTUAL (fuel,
% SoC) state at end-of-loiter for THIS design point, can cruise-back +
% landing complete with propulsive power capped to motorCfg.out_frac of
% the altitude-derated engine output at each phase? Same physics as the
% main mission loop (cruiseSplit-style split), just re-run standalone
% from the loiter-end boundary condition with the reduced power cap.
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
% Conventional single-engine variant of the same airframe, for quantifying
% what hybridisation costs in endurance and buys in quiet time.
%
% [FIX] Previously sized the baseline engine at P.takeoff (120 kW) - but
% that number was always our documented COMBINED engine+battery burst
% assumption for the hybrid, not a real standalone engine rating. Sizing
% a conventional engine off a hybrid's burst figure is circular and gives
% the baseline an unrealistic mass windfall (a smaller, lighter engine
% than it should need, freeing mass into fuel it shouldn't get).
%
% Corrected: size the baseline engine at CLIMB power (the real sustained
% power a conventional aircraft must produce unaided - the same logic
% that sizes a real aircraft's engine). Takeoff burst then EXCEEDS this
% engine's capacity, same as any conventional aircraft accepts a longer
% ground roll instead of an oversized cruise engine; takeoff fuel is
% conservatively capped at the engine's rated power for this comparison
% (documented simplification - not a full baseline takeoff-roll model).
%
% Also adds a partial-load BSFC penalty: real IC/turboshaft engines run
% less efficiently below rated power. A bigger unaided engine spends most
% of the mission well below its rated power (cruise/loiter), so ignoring
% this flatters the baseline. Approximation: BSFC degrades up to +30% at
% near-zero load, tapering to the rated SFC at full load - a standard
% simplified engineering approximation, not manufacturer test data.
    base.eng_kW = P.climb;   % sized for real sustained demand, not a burst figure
    base.engine_mass_kg = base.eng_kW * M.specific_engine_mass;
    fixed = M.payload + M.airframe + M.avionics;      % no generator, no motor
    base.fuel_kg = M.MTOW - fixed - base.engine_mass_kg;
    t_leg = (radius_km/P.cruise_speed_kmh)*3600;

    effSFC = @(P_demand) M.SFC * (1 + 0.30*max(0, 1 - min(1, P_demand/base.eng_kW)));

    P_takeoff_eff = min(P.takeoff, base.eng_kW); % engine can't exceed its own rating
    fuel_phases = P_takeoff_eff*P.t_takeoff/3600 * effSFC(P_takeoff_eff) + ...
                  P.climb*P.t_climb/3600 * effSFC(P.climb) + ...
                  2*P.cruise*t_leg/3600 * effSFC(P.cruise) + ...
                  P.landing*P.t_landing/3600 * effSFC(P.landing);
    base.loiter_hr = max(0, (base.fuel_kg - fuel_phases)/(P.loiter*effSFC(P.loiter)));
    base.hr = base.loiter_hr + (P.t_takeoff + P.t_climb + 2*t_leg + P.t_landing)/3600;
end

%% ================= MISSION PHYSICS =================
function simData = precomputeMission(eng_kW, batt_kWh, radius_km, dt, CFG, headwind_kmh, tailwind_kmh, alt_cruise_m, chosenChem, chosenMotor)
    if nargin < 4 || isempty(dt),  dt = 10;  end
    if nargin < 5, CFG.fix_charge_fuel = true; end
    if nargin < 6 || isempty(headwind_kmh), headwind_kmh = 0; end
    if nargin < 7 || isempty(tailwind_kmh), tailwind_kmh = 0; end
    if nargin < 8 || isempty(alt_cruise_m), alt_cruise_m = 5000; end
    % [FIX 14/15] Defaults match Phase 4A-4C's flight-ready baseline (NMC,
    % single motor) so any caller that hasn't been updated to pass a
    % chemistry/motor selection still gets the validated design point,
    % not a silently different one.
    if nargin < 9 || isempty(chosenChem)
        chosenChem = struct('name','Li-ion NMC (flight-ready)', 'specE',150, 'Ccont',3.0, 'Cpeak',5.0);
    end
    if nargin < 10 || isempty(chosenMotor)
        chosenMotor = struct('name','Single motor (Max Endurance)', 'count',1, 'mass_kg',25.0, 'out_frac',0);
    end

    %% --- mass model ---
    M.MTOW = 1000; M.payload = 200; M.airframe = 350; M.avionics = 75;
    % [FIX 15] Motor mass now comes from the selected configuration
    % (Phase 4C: single = 25 kg, twin = 25*1.20 = 30 kg total, +20% stated
    % overhead) instead of a hardcoded single-motor 25 kg.
    M.generator = 30; M.motor = chosenMotor.mass_kg;
    M.specific_engine_mass = 0.8;          % kg/kW
    % [FIX 14] Battery specific energy now comes from the selected
    % chemistry (Phase 4B database) instead of a hardcoded NMC-only 150
    % Wh/kg -- a higher-density chemistry frees real mass into fuel.
    M.battery_specific_energy = chosenChem.specE;  % Wh/kg (pack level)
    M.SFC = 0.35;                          % kg/kWh brake specific fuel consumption
    M.LHV_MJkg = 43.5;                     % fuel lower heating value
    % [FIX 13] elec_eff moved 0.90 -> 0.92 (= validated eta_gen, AC
    % generator, Phase 4B/4C/5A) -- see header FIX 13 note.
    elec_eff = 0.92;
    SoC_min = 0.20; SoC_max = 1.00; SoC_init = 1.00;

    %% --- phase power / speed schedule ---
    % [FIX 9] Phase powers were previously HARDCODED constants derived
    % offline from a single 5000m Day1 run. Cruise altitude is now a live
    % design variable (ALT slider, 3-10km per the problem statement's own
    % Table 3), so phase powers must be recomputed from the actual
    % aerodynamics at whatever altitude is currently selected. Design
    % airspeeds per phase are held fixed (Day1's chosen values); only
    % ALTITUDE (air density, drag, CL) varies with the slider.
    Aero.S=10; Aero.AR=14; Aero.e=0.8; Aero.CD0=0.025; Aero.eta_prop=0.80;
    aeroRhoSL = 1.225;
    aeroSigma = @(hh) ((288.15-0.0065*hh)/288.15)^(9.80665/(287.05*0.0065)-1);
    aeroRho   = @(hh) aeroRhoSL*aeroSigma(hh);
    Paero_kW  = @(V,hh) local_power_required(V, aeroRho(hh), M.MTOW*9.81, Aero.S, Aero.AR, Aero.e, Aero.CD0, Aero.eta_prop);

    h_climb_avg   = alt_cruise_m/2;
    h_loiter_alt  = max(alt_cruise_m - 1000, 500);
    h_landing_avg = alt_cruise_m/2;   % symmetric with climb, same convention as the engine-availability derating below
    V_cruise_ms = 69.44; V_climb_ms = 41.67; V_loiter_ms = 43.00; V_landing_ms = 40.00; ROC_ms = 5;

    P.takeoff = 60+60;   % documented fixed engine+battery burst (Phase 1 assumption) -- not altitude-dependent
    P.climb   = Paero_kW(V_climb_ms, h_climb_avg) + (M.MTOW*9.81*ROC_ms/1000)/Aero.eta_prop;
    P.cruise  = Paero_kW(V_cruise_ms, alt_cruise_m);
    P.loiter  = Paero_kW(V_loiter_ms, h_loiter_alt);
    P.landing = Paero_kW(V_landing_ms, h_landing_avg);
    % [FIX 9 bonus] P.landing is now evaluated at the SAME average-descent
    % altitude (alt_cruise_m/2) used for eng_kW_landing below -- previously
    % P.landing was a sea-level demand number compared against a 2500m
    % available-power number, an apples-to-oranges mismatch. Now consistent.

    %% --- [FIX 4] Altitude-derated engine power ---
    % Engine rated power (eng_kW, from the slider) is a SEA-LEVEL rating.
    % Previously the sim assumed the engine could deliver full rated power
    % at ANY altitude, including 5000m cruise/loiter - unrealistic for any
    % unboosted engine. The problem statement's preferred architecture is
    % a TURBOSHAFT (not the piston "ICE ENGINE" our flow diagram had been
    % labelled - now corrected), so a turboshaft-appropriate lapse model is
    % used: available power scales with the ISA air density ratio (sigma),
    % which is gentler than the classic Gagg-Farrar piston-engine formula
    % (~sigma^1 vs piston's ~1.132*sigma-0.132) - a documented, defensible
    % simplification in the absence of a specific manufacturer lapse curve.
    isaSigma = @(h) ((288.15 - 0.0065*h)/288.15) ^ (9.80665/(287.05*0.0065) - 1);
    engAvail = @(h) eng_kW * isaSigma(h);

    eng_kW_takeoff = engAvail(0);              % sea level - negligible derate
    eng_kW_climb   = engAvail(h_climb_avg);    % climb average altitude (matches P.climb's own derivation)
    eng_kW_cruise  = engAvail(alt_cruise_m);   % cruise/loiter altitude
    eng_kW_landing = engAvail(h_landing_avg);  % average descent altitude, symmetric with climb
    V_climb_kmh = 41.7*3.6; V_takeoff_kmh = 40.6*3.6; V_loiter = 43.0*3.6; V_landing = 40.0*3.6;
    ROC = 5; h_cruise = alt_cruise_m;
    P.t_climb = h_cruise/ROC; P.t_takeoff = 15; P.t_landing = 5*60;
    P.cruise_speed_kmh = 250;
    cruise_speed_kmh = P.cruise_speed_kmh;
    t_climb = P.t_climb; t_takeoff = P.t_takeoff; t_landing = P.t_landing;

    engine_mass_kg  = eng_kW * M.specific_engine_mass;
    battery_mass_kg = (batt_kWh*1000) / M.battery_specific_energy;
    fixed_mass = M.payload + M.airframe + M.avionics + M.generator + M.motor;
    fuel_mass_kg = M.MTOW - fixed_mass - engine_mass_kg - battery_mass_kg;

    %% --- BMS pack build (documented assumptions) ---
    % 21700-class NMC cell: 3.70 V nominal, 5.0 Ah -> 18.5 Wh, 15 mOhm DCIR.
    % Series count fixed at 112S for a ~414 V nominal HV bus; parallel count
    % derived from the requested pack energy.
    B.cell_Wh = 18.5; B.cell_Ah = 5.0; B.cell_R = 0.015; B.nS = 112;
    B.V_cell_min = 3.00; B.V_cell_max = 4.20;
    nCellsTotal = max(B.nS, round(batt_kWh*1000/B.cell_Wh));
    B.nP = max(1, round(nCellsTotal/B.nS));
    B.Ah_pack = B.nP * B.cell_Ah;
    B.R_pack  = B.cell_R * B.nS / B.nP;              % ohm
    B.V_nom   = B.nS * 3.70;
    B.mass_kg = battery_mass_kg;
    B.C_cont_max = chosenChem.Ccont;      % [FIX 14] continuous discharge limit, from selected chemistry
    B.C_peak_max = chosenChem.Cpeak;      % [FIX 14] peak (<30 s) discharge limit, from selected chemistry
    B.T_amb_ground_C = 30;   % hot-day ground ambient
    B.T_warn_C = 45; B.T_alarm_C = 55;
    B.T_lowWarn_C = 5;       % below this, Li-ion discharge capability derates
    B.cp_J_kgK = 1000;       % pack-average specific heat
    B.hA_kW_K = 0.004 * max(battery_mass_kg,1);   % bay cooling conductance
    B.heat_frac = 0.60;      % fraction of path loss dissipated inside the pack
    B.EFC_EOL = 1000;        % equivalent full cycles to end of life
    B.fade_EOL = 0.20;       % 20 % capacity fade at EOL
    B.V_pack_min = B.nS * B.V_cell_min;

    %% --- degenerate case: no mass left for fuel ---
    if fuel_mass_kg <= 5
        simData = blankSim(B, max(fuel_mass_kg,0), batt_kWh, SoC_init);
        simData.failReason = sprintf(['INFEASIBLE - mass budget closed out: only %.1f kg left for fuel ' ...
            '(engine %.0f kg + battery %.0f kg).'], fuel_mass_kg, engine_mass_kg, battery_mass_kg);
        simData.baseline = thermalBaseline(radius_km, P, M);
        return;
    end

    %% --- [Wind] ground speed differs from airspeed on each leg ---
    % Aerodynamic power (P.cruise, CL, etc.) depends on AIRSPEED, which is
    % unchanged by wind - the aircraft still flies at the same true airspeed
    % through the air. What wind changes is GROUND SPEED, and therefore how
    % long each leg takes (and how much fuel/battery it consumes) to cover
    % the same ground distance (radius_km). Headwind opposes cruise-out;
    % tailwind aids cruise-back. Floor at 10 km/h to avoid a runaway leg
    % duration if headwind were ever set unrealistically close to airspeed.
    groundspeed_out  = max(10, cruise_speed_kmh - headwind_kmh);
    groundspeed_back = cruise_speed_kmh + tailwind_kmh;
    t_cruise_out  = (radius_km/groundspeed_out)*3600;
    t_cruise_back = (radius_km/groundspeed_back)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init;
    battery_kWh_remaining = SoC*batt_kWh;

    %% --- return-leg fuel reserve ---
    % [FIX 2] the engine also recharges on the way home, so the reserve must
    % budget (P_cruise + P_sur), not P_cruise alone. Without this the mission
    % finished ~0.3 kg into negative fuel.
    % [FIX 4] must use the ALTITUDE-DERATED cruise capacity here too, or the
    % reserve would assume more engine power than the cruise-back leg can
    % actually deliver, undersizing the reserve.
    % [Wind] reserve must budget the RETURN leg's actual duration
    % (t_cruise_back, tailwind-adjusted), not a generic symmetric leg time.
    if P.cruise <= eng_kW_cruise
        P_cruise_eng = P.cruise; P_sur_cruise = (eng_kW_cruise - P.cruise)*0.5;
    else
        P_cruise_eng = eng_kW_cruise;   P_sur_cruise = 0;
    end
    if ~CFG.fix_charge_fuel, P_sur_cruise = 0; end
    P_landing_eng = min(P.landing, eng_kW_landing);
    total_reserve = ((P_cruise_eng + P_sur_cruise)*(t_cruise_back/3600))*M.SFC ...
                  + (P_landing_eng*(t_landing/3600))*M.SFC;

    QUIET_PERIOD = 3600; QUIET_DUR = 600; QUIET_MIN_SOC = 0.35;

    %% --- log arrays ---
    T=[]; R=[]; C=[]; A=[]; AS=[]; PE=[]; PB=[]; SC=[]; FL=[]; EP=[]; MP=[]; EF=[]; PH=[]; PHN={};
    FR=[]; DEM=[];                              % fuel rate, propulsive demand
    CR=[]; PV=[]; PI=[]; PT=[]; AT=[]; SH=[]; EC=[];   % BMS channels

    %% --- BMS running state ---
    T_pack = B.T_amb_ground_C; fade = 0; EFC = 0; Ah_thru = 0;
    peakC = 0; peakT = -99; minT = 99; minSoC = SoC_init; minV = 1e9;

    t_total = 0; quiet_time = 0; feasible = 1; range_so_far = 0;
    failReason = '';

    % --- nested logging step: advances energy state AND BMS state together ---
    function ok = logStep(P_eng_shaft, P_batt_out, P_sur, alt_now, P_demand, phIdx, phName, rangeNow, crossNow, forceHonest)
        if nargin < 10, forceHonest = false; end
        ok = 1;
        % [FIX 1, refined] The CFG.fix_charge_fuel toggle exists to let you
        % reproduce/compare the ORIGINAL historical bug, which only ever
        % existed in the CRUISE-phase surplus-charging path (cruiseSplit()).
        % The loiter fuzzy-EMS charging path was already fuel-honest in the
        % original code (P_eng there always included the charge power), so
        % it must stay fuel-honest regardless of the CFG toggle -- callers
        % pass forceHonest=true for loiter so the legacy comparison is fair
        % and doesn't overstate the bug's real historical impact.
        if CFG.fix_charge_fuel || forceHonest
            P_eng_fuel = P_eng_shaft + P_sur;
        else
            P_eng_fuel = P_eng_shaft;
        end
        fuel_kg = fuel_kg - (P_eng_fuel*dt/3600)*M.SFC;
        bc = -(P_batt_out*dt/3600)/elec_eff + (P_sur*dt/3600)*elec_eff;
        raw = battery_kWh_remaining + bc;
        if raw < SoC_min*batt_kWh - 1e-6
            feasible = 0;
            failReason = 'INFEASIBLE - battery hit the 20% SoC floor: it cannot deliver the required power.';
            ok = 0; return;
        end
        battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
        SoC = battery_kWh_remaining/batt_kWh;
        if fuel_kg <= -2
            feasible = 0;
            failReason = 'INFEASIBLE - fuel exhausted before the mission closed.';
            ok = 0; return;
        end

        % ---------- BMS: electrical ----------
        P_b_net = P_batt_out - P_sur;                      % + discharge, - charge
        V_oc = B.nS * (3.30 + 0.90*SoC);                   % linear OCV, 3.30-4.20 V/cell
        I_pack = P_b_net*1000 / max(V_oc,1);
        V_term = V_oc - I_pack*B.R_pack;
        C_rate = abs(I_pack)/B.Ah_pack;

        % ---------- BMS: thermal (lumped, vs ISA ambient) ----------
        T_amb = B.T_amb_ground_C - 6.5*(alt_now/1000);
        Q_kW = abs(P_b_net)*(1-elec_eff)*B.heat_frac;      % consistent with elec_eff
        T_pack = T_pack + (Q_kW - B.hA_kW_K*(T_pack - T_amb)) / (B.mass_kg*B.cp_J_kgK/1000) * dt;

        % ---------- BMS: State of Health ----------
        dEFC = abs(P_b_net)*dt/3600 / (2*batt_kWh);        % charge+discharge throughput
        kT = 2^((T_pack - 25)/10);                          % Arrhenius rule of thumb
        kC = 1 + 0.25*max(0, C_rate - 1);                   % C-rate stress
        fade = fade + (B.fade_EOL/B.EFC_EOL)*dEFC*kT*kC;
        EFC = EFC + dEFC;
        Ah_thru = Ah_thru + abs(I_pack)*dt/3600;

        peakC = max(peakC, C_rate); peakT = max(peakT, T_pack); minT = min(minT, T_pack);
        minSoC = min(minSoC, SoC);  minV = min(minV, V_term);

        % ---------- overall efficiency: fuel chemical + battery -> shaft ----------
        P_fuel_chem = (P_eng_fuel*M.SFC) * M.LHV_MJkg*1000/3600;   % kW
        eta = 100 * P_demand / max(P_fuel_chem + max(P_b_net,0), 1e-6);

        t_total = t_total + dt;
        T(end+1)=t_total; R(end+1)=rangeNow; C(end+1)=crossNow; A(end+1)=alt_now;
        AS(end+1)=phaseSpeed(phIdx); PE(end+1)=P_eng_fuel; PB(end+1)=P_b_net;
        SC(end+1)=SoC; FL(end+1)=fuel_kg; DEM(end+1)=P_demand;
        % [FIX 11] EP was 100*P_eng_fuel/eng_kW, i.e. load relative to the
        % SEA-LEVEL nameplate rating. Once [FIX 4] made available engine
        % power derate with altitude, that made the ENGINE LOAD tile
        % misleading: e.g. at 10 km cruise an engine pinned at its full
        % altitude-available power (already maxed out, zero headroom) could
        % still read a comfortable 40-50% here just because it's far below
        % its SEA-LEVEL rating -- hiding exactly the stress condition this
        % tile exists to show. Now expressed against what the engine can
        % actually deliver at the current altitude.
        EP(end+1)=100*P_eng_fuel/max(engAvail(alt_now),eps); MP(end+1)=P_demand;
        EF(end+1)=eta; FR(end+1)=P_eng_fuel*M.SFC;
        PH(end+1)=phIdx; PHN{end+1}=phName;
        CR(end+1)=C_rate; PV(end+1)=V_term; PI(end+1)=I_pack;
        PT(end+1)=T_pack; AT(end+1)=T_amb; SH(end+1)=100*(1-fade); EC(end+1)=EFC;
    end

    function v = phaseSpeed(ph)
        switch ph
            case 1, v = V_takeoff_kmh;
            case 2, v = V_climb_kmh;
            case 3, v = cruise_speed_kmh;
            case 4, v = V_loiter;
            otherwise, v = V_landing;
        end
    end

    %% --- Phase 1: Takeoff ---
    P_eng = min(P.takeoff, eng_kW_takeoff); P_batt = max(0, P.takeoff-eng_kW_takeoff);
    for k = 1:max(round(t_takeoff/dt),1)
        if ~logStep(P_eng, P_batt, 0, 0, P.takeoff, 1, 'Takeoff', range_so_far, 0), break; end
    end

    %% --- Phase 2: Climb ---
    if feasible
        if P.climb <= eng_kW_climb, P_eng = P.climb; P_batt = 0;
        else,                      P_eng = eng_kW_climb;  P_batt = P.climb - eng_kW_climb; end
        n = round(t_climb/dt);
        for k = 1:n
            range_so_far = range_so_far + (V_climb_kmh/3600)*dt;
            if ~logStep(P_eng, P_batt, 0, h_cruise*(k/n), P.climb, 2, 'Climb', range_so_far, 0), break; end
        end
    end

    %% --- Phase 3: Cruise-out ---
    if feasible
        [P_eng, P_batt, P_sur] = cruiseSplit(P.cruise, eng_kW_cruise, CFG);
        n = round(t_cruise_out/dt);
        for k = 1:n
            range_so_far = range_so_far + (groundspeed_out/3600)*dt;
            if ~logStep(P_eng, P_batt, P_sur, h_cruise, P.cruise, 3, 'Cruise-Out', range_so_far, 0), break; end
        end
    end

    %% --- Phase 4: Loiter (fuzzy EMS + scheduled quiet windows) ---
    quiet_min_total = 0;
    if feasible
        spare_kW = eng_kW_cruise - P.loiter;
        loiter_start = t_total; last_slot = -1; allow_win = false;
        theta = 0; loiter_r_km = max(1, radius_km*0.02);
        base_range = range_so_far;
        guard = 0;
        while fuel_kg > total_reserve && feasible && guard < 40000
            guard = guard + 1;
            tin = t_total - loiter_start;
            slot = floor(tin/QUIET_PERIOD);
            due = mod(tin, QUIET_PERIOD) < QUIET_DUR;
            if slot ~= last_slot
                last_slot = slot; allow_win = (SoC > QUIET_MIN_SOC);
            end
            if due && allow_win
                P_eng = 0; P_batt = P.loiter; P_sur = 0; quiet_time = quiet_time + dt;
            elseif spare_kW < 0
                % [FIX 4] Derated engine capacity at altitude is below
                % loiter demand (possible for smaller engines once
                % altitude derating is applied) - the fuzzy controller's
                % charge/discharge preference is irrelevant here; physics
                % forces the engine to its ceiling and the battery must
                % cover the rest, same as the forced-deficit logic already
                % used in takeoff/climb/landing.
                P_eng = eng_kW_cruise; P_batt = P.loiter - eng_kW_cruise; P_sur = 0;
            else
                act = fuzzy_ems(SoC*100);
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
        quiet_min_total = quiet_time/60;
        range_so_far = base_range;
    end

    %% --- Phase 5: Cruise-back ---
    if feasible
        [P_eng, P_batt, P_sur] = cruiseSplit(P.cruise, eng_kW_cruise, CFG);
        n = round(t_cruise_back/dt);
        for k = 1:n
            range_so_far = max(0, range_so_far - (groundspeed_back/3600)*dt);
            if ~logStep(P_eng, P_batt, P_sur, h_cruise, P.cruise, 3, 'Cruise-Back', range_so_far, 0), break; end
        end
    end

    %% --- Phase 6: Landing ---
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
        simData.failReason = 'INFEASIBLE - failed on the first time step.';
        simData.baseline = thermalBaseline(radius_km, P, M);
        return;
    end

    %% --- motor rating: 110 % of peak propulsive demand actually seen ---
    motor_rated_kW = max(1, max(MP) * 1.10);
    MPpct = 100 * MP / motor_rated_kW;

    %% --- (4) exact thermal / electric power decomposition ---
    % Identity: P_eng = P_demand - P_batt in every phase, so:
    %   band1 thermal->prop   = P_eng - max(-P_batt,0)
    %   band2 battery->prop   = max(P_batt,0)
    %   band3 thermal->charge = max(-P_batt,0)
    % band1+band2 = P_demand exactly; all three sum to generated power.
    P_b_prop  = max(PB, 0);
    P_th_chg  = max(-PB, 0);
    P_th_prop = PE - P_th_chg;
    thermShare = 100 * P_th_prop ./ max(DEM, 1e-6);

    E_th_cum = cumsum(PE)*dt/3600;
    E_bo_cum = cumsum(P_b_prop)*dt/3600;
    E_bi_cum = cumsum(P_th_chg)*dt/3600;
    E_pr_cum = cumsum(DEM)*dt/3600;

    %% --- (3) fuel consumption channels ---
    fuelUsed = fuel_mass_kg - FL;

    %% --- (2) endurance build-up channels ---
    endur_h = T/3600;
    endurRate = endur_h ./ max(fuelUsed, 0.01);                      % h per kg burnt
    usable_now = max(FL - total_reserve, 0);
    % Projection uses the mission-average burn rate, not the instantaneous one:
    % during an electric-only quiet window the instantaneous rate is 0 kg/h and
    % an instantaneous projection would blow up to infinity.
    FR_avg = fuelUsed ./ max(endur_h, 1e-6);
    endurProj = endur_h + usable_now ./ max(FR_avg, 0.1);

    %% --- BMS verdict ---
    reasons = {};
    verdict = 'NOMINAL';
    if peakC > B.C_peak_max
        reasons{end+1} = sprintf('peak %.2f C exceeds the %.1f C cell peak limit', peakC, B.C_peak_max);
        verdict = 'ALARM';
    elseif peakC > B.C_cont_max
        reasons{end+1} = sprintf('peak %.2f C above the %.1f C continuous rating', peakC, B.C_cont_max);
        verdict = 'CAUTION';
    end
    if peakT > B.T_alarm_C
        reasons{end+1} = sprintf('pack reached %.1f degC', peakT); verdict = 'ALARM';
    elseif peakT > B.T_warn_C
        reasons{end+1} = sprintf('pack reached %.1f degC', peakT);
        if ~strcmp(verdict,'ALARM'), verdict = 'CAUTION'; end
    end
    if minT < B.T_lowWarn_C
        reasons{end+1} = sprintf('cold-soak to %.1f degC at altitude derates discharge capability', minT);
        if ~strcmp(verdict,'ALARM'), verdict = 'CAUTION'; end
    end
    if minV < B.V_pack_min
        reasons{end+1} = sprintf('terminal voltage sagged to %.0f V, below the %.0f V pack floor', minV, B.V_pack_min);
        verdict = 'ALARM';
    end
    if isempty(reasons)
        bmsReason = 'All channels inside declared cell limits.';
    else
        bmsReason = ['BMS flags: ' strjoin(reasons, '; ') '.'];
    end

    %% --- pack it up ---
    simData.t=T; simData.range=R; simData.cross=C; simData.alt=A; simData.airspeed=AS;
    simData.Peng=PE; simData.Pbatt=PB; simData.SoC=SC; simData.fuel=FL; simData.Pdem=DEM;
    simData.engPct=EP; simData.motorPct=MPpct; simData.eff=EF;
    simData.phaseIdx=PH; simData.phaseName=PHN;

    simData.fuelRate=FR; simData.fuelUsed=fuelUsed;
    simData.fuel0=fuel_mass_kg; simData.reserve_kg=total_reserve;
    simData.fuel_used_tot=fuelUsed(end);

    simData.P_th_prop=P_th_prop; simData.P_b_prop=P_b_prop; simData.P_th_chg=P_th_chg;
    simData.thermShare=thermShare;
    simData.E_th_cum=E_th_cum; simData.E_bo_cum=E_bo_cum;
    simData.E_bi_cum=E_bi_cum; simData.E_pr_cum=E_pr_cum;
    simData.thermShare_tot = 100*(E_pr_cum(end) - E_bo_cum(end))/max(E_pr_cum(end),eps);

    simData.C_rate=CR; simData.packV=PV; simData.packI=PI;
    simData.packT=PT; simData.ambT=AT; simData.SoH=SH; simData.EFC=EC;
    simData.BMS=B; simData.bmsVerdict=verdict; simData.bmsReason=bmsReason;
    simData.peakC=peakC; simData.peakT=peakT; simData.minT=minT;
    simData.minSoC=minSoC; simData.minV=minV;
    simData.SoH_end=SH(end); simData.Ah_thru=Ah_thru;
    simData.EFC_total=EFC;
    simData.sorties_to_EOL = B.fade_EOL / max(1-SH(end)/100, 1e-12);
    simData.DoD = 100*(SoC_init - minSoC);

    simData.endurRate=endurRate; simData.endurProj=endurProj;
    simData.feasible=feasible;
    simData.total_hr=T(end)/3600;
    simData.quiet_min=quiet_min_total;
    simData.motor_rated_kW=motor_rated_kW;
    if feasible, simData.failReason = ''; else, simData.failReason = failReason; end

    simData.baseline = thermalBaseline(radius_km, P, M);
    endurance_cost = max(simData.baseline.hr - simData.total_hr, 1e-6);
    simData.quiet_per_hr_traded = quiet_min_total / endurance_cost;

    % [FIX 15] Everything checkMotorOutRTB() needs to replay Phase 4C's
    % engineOutRtbCheck against THIS design point's actual end-of-loiter
    % (fuel, SoC), without re-deriving mission constants from scratch.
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
        P_eng = eng_kW;   P_batt = P_cruise - eng_kW; P_sur = 0;
    end
    % In legacy mode (CFG.fix_charge_fuel = false) P_sur is still returned but
    % logStep books no fuel for it -- which reproduces the original [FIX 1] bug.
end

%% ================= DEGENERATE / BLANK SIM =================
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
    s.BMS=B; s.bmsVerdict='NO DATA'; s.bmsReason='Mission did not start; no BMS samples logged.';
    s.peakC=z; s.peakT=B.T_amb_ground_C; s.minT=B.T_amb_ground_C;
    s.minSoC=SoC_init; s.minV=B.V_nom; s.SoH_end=100; s.Ah_thru=z; s.EFC_total=z;
    s.sorties_to_EOL=Inf; s.DoD=z;
    s.endurRate=z; s.endurProj=z;
    s.feasible=0; s.total_hr=z; s.quiet_min=z; s.motor_rated_kW=z;
    s.quiet_per_hr_traded=z; s.failReason='INFEASIBLE.';
end

%% ================= FUZZY EMS =================
function battery_action = fuzzy_ems(SoC_pct)
% Memoised wrapper: identical Mamdani law to fuzzy_ems_core, evaluated once
% on a 0.5 %-SoC grid then linearly interpolated. ~100x faster, which is what
% makes the battery-capacity sensitivity sweep affordable.
    persistent SoCgrid LUT
    if isempty(LUT)
        SoCgrid = 0:0.5:100;
        LUT = zeros(size(SoCgrid));
        for ii = 1:numel(SoCgrid)
            LUT(ii) = fuzzy_ems_core(SoCgrid(ii));
        end
    end
    battery_action = interp1(SoCgrid, LUT, min(100, max(0, SoC_pct)), 'linear');
end

function battery_action = fuzzy_ems_core(SoC_pct)
    muLow  = trapmf(SoC_pct, [0 0 30 60]);
    muMed  = trimf(SoC_pct,  [25 50 75]);
    muHigh = trapmf(SoC_pct, [40 70 100 100]);
    x = linspace(-100,100,401);
    outCharge = trimf(x,[0 50 100]); outNeutral = trimf(x,[-20 0 20]); outDischarge = trimf(x,[-100 -50 0]);
    agg = max(min(muLow,outCharge), max(min(muMed,outNeutral), min(muHigh,outDischarge)));
    if sum(agg)==0
        battery_action = 0;
    else
        battery_action = sum(x.*agg)/sum(agg);
    end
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
    % Same aerodynamic power-required physics as the standalone Day1
    % study (power_required.m), reused here so phase powers live-track
    % the ALT slider instead of being frozen offline constants.
    q = 0.5*rho*V_ms^2;
    CL = W_N/(q*S);
    CD = CD0 + CL^2/(pi*e*AR);
    D = CD*q*S;
    P_aero = D*V_ms;              % Watts
    P_shaft_kW = (P_aero/eta_prop)/1000;
end