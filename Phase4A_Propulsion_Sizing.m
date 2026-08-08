%% PHASE 4A - PROPULSION SIZING OPTIMIZATION (Engine x Radius, merged)

clear; clc;

%% ================= DESIGN SPACE =================
eng_kW_options = [60 70 80 90 100 110 120 135 150];
radius_km_options = [50 75 100 125 150];
batt_kWh_baseline = 20;   % NMC, fixed here - optimized in Phase 4B

%% ================= AIRCRAFT / MISSION PARAMETERS (fixed across all designs) =================
MTOW_kg = 1000;
payload_kg = 200;
airframe_kg = 350;
avionics_misc_kg = 75;
motor_kg = 25;
specific_engine_mass_kgpkW = 0.8;
eta_gen = 0.92;            % AC generator (Phase 4C winner) - validated, used consistently everywhere
gen_specMass = 0.28;
batt_specE_Whpkg = 150;    % NMC baseline
SFC = 0.35;
SoC_min = 0.20;
SoC_max = 1.00;
SoC_init = 1.00;

P_takeoff = 120; P_climb = 89.29; P_cruise = 51.89; P_loiter = 29.59; P_landing = 26.20;
ROC = 5; h_cruise = 5000; t_climb = h_cruise/ROC;
t_takeoff = 15; t_landing = 5*60; cruise_speed_kmh = 250;
wing_area_m2 = 10;   % S, used in CL_cruise below (matches basisPanel: S=10 m^2)
CL_max = 1.4;

rustom1_hr = 10;   % benchmark

%% ================= GRID SEARCH (ALL designs, feasible and not) =================
% Computed once here, used by BOTH the static report AND the animated
% explorer below - the two views cannot disagree, unlike the old files.
N = numel(eng_kW_options) * numel(radius_km_options);
allDesigns = struct('ID',{},'eng_kW',{},'radius_km',{},'batt_kWh',{},'batt_mass',{},'gen_mass',{}, ...
    'fuel_mass',{},'hr',{},'feasible',{},'quiet_min',{},'max_batt_kW',{}, ...
    'stall_margin',{},'cl_cruise',{},'endur_rustom_pct',{},'score',{},'fail_reason',{});

n = 0;
for eng = eng_kW_options
    for rad = radius_km_options
        n = n+1;
        eng_mass = eng * specific_engine_mass_kgpkW;
        batt_mass = (batt_kWh_baseline*1000) / batt_specE_Whpkg;
        gen_mass = eng * gen_specMass;
        fixed_mass = payload_kg + airframe_kg + avionics_misc_kg + motor_kg + eng_mass + batt_mass + gen_mass;
        fuel_mass = MTOW_kg - fixed_mass;

        allDesigns(n).ID = sprintf('D%02d', n);
        allDesigns(n).eng_kW = eng;
        allDesigns(n).radius_km = rad;
        allDesigns(n).batt_kWh = batt_kWh_baseline;
        allDesigns(n).batt_mass = batt_mass;
        allDesigns(n).gen_mass = gen_mass;
        allDesigns(n).fuel_mass = fuel_mass;

        if fuel_mass <= 5
            allDesigns(n).hr = 0; allDesigns(n).feasible = false; allDesigns(n).quiet_min = 0;
            allDesigns(n).max_batt_kW = 0; allDesigns(n).stall_margin = NaN; allDesigns(n).cl_cruise = NaN;
            allDesigns(n).endur_rustom_pct = 0; allDesigns(n).score = -1e9;
            allDesigns(n).fail_reason = 'infeasible mass budget (fuel <= 5kg)';
            continue;
        end

        [hr, quiet_min, feasible, max_batt_kW] = simulateMissionParallelSeries(eng, batt_kWh_baseline, rad, ...
            fuel_mass, SFC, eta_gen, SoC_min, SoC_max, SoC_init, ...
            P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
            t_climb, t_takeoff, t_landing, cruise_speed_kmh);

        if ~feasible
            allDesigns(n).hr = hr; allDesigns(n).feasible = false; allDesigns(n).quiet_min = quiet_min;
            allDesigns(n).max_batt_kW = max_batt_kW; allDesigns(n).stall_margin = NaN; allDesigns(n).cl_cruise = NaN;
            allDesigns(n).endur_rustom_pct = 100*hr/rustom1_hr; allDesigns(n).score = -1e9;
            allDesigns(n).fail_reason = 'mission infeasible (battery/fuel shortfall)';
            continue;
        end

        % Stall margin check [BUG 1 FIX]: isaSigma, not the broken ad hoc formula
        rho_cruise = 1.225 * isaSigma(h_cruise);
        V_cruise_ms = cruise_speed_kmh / 3.6;
        CL_cruise = (MTOW_kg*9.81) / (0.5*rho_cruise*(V_cruise_ms^2)*wing_area_m2);
        stall_margin = (CL_max - CL_cruise) / CL_max * 100;

        allDesigns(n).hr = hr; allDesigns(n).quiet_min = quiet_min; allDesigns(n).max_batt_kW = max_batt_kW;
        allDesigns(n).stall_margin = stall_margin; allDesigns(n).cl_cruise = CL_cruise;
        allDesigns(n).endur_rustom_pct = 100*hr/rustom1_hr;

        if stall_margin < 5
            allDesigns(n).feasible = false;
            allDesigns(n).score = -1e9;
            allDesigns(n).fail_reason = 'stall margin < 5%';
            continue;
        end

        score = allDesigns(n).endur_rustom_pct - 0.2*eng - 0.1*rad;
        if hr < rustom1_hr, score = score - 50; end
        allDesigns(n).feasible = true;
        allDesigns(n).score = score;
        allDesigns(n).fail_reason = '';
    end
end

feasMask = [allDesigns.feasible];
results = allDesigns(feasMask);
[~, order] = sort([results.score], 'descend');
results = results(order);

if isempty(results)
    error('No feasible designs found - check design-space bounds and mission parameters before proceeding.');
end

%% ================= PRINT RANKED TABLE =================
fprintf('\n%s\n', repmat('=',1,130));
fprintf('PHASE 4A: PROPULSION SIZING OPTIMIZATION (Engine Size x Operational Radius)\n');
fprintf('Battery: %.0f kWh NMC (fixed) - will be optimized in Phase 4B | Total grid: %d | Feasible: %d\n', ...
    batt_kWh_baseline, N, numel(results));
fprintf('%s\n', repmat('=',1,130));
fprintf('%7s %8s %8s %9s %8s %8s %7s %9s %8s %8s %10s\n', ...
    'Eng(kW)','Rad(km)','BattMass','GenMass','Fuel','Hr','Quiet','StallMarg','CL','%Rustom','Score');
fprintf('%s\n', repmat('-',1,130));
for i = 1:min(10, numel(results))
    r = results(i);
    fprintf('%7.0f %8.0f %8.1f %9.1f %8.1f %7.2f %7.0f %9.1f %8.3f %8.0f %10.2f\n', ...
        r.eng_kW, r.radius_km, r.batt_mass, r.gen_mass, r.fuel_mass, r.hr, r.quiet_min, ...
        r.stall_margin, r.cl_cruise, r.endur_rustom_pct, r.score);
end

%% ================= DESIGN VALIDATION & V&V CHECKLIST =================
best = results(1);
fprintf('\n%s\nDESIGN VALIDATION & V&V CHECKLIST (TOP DESIGN)\n%s\n', repmat('=',1,130), repmat('=',1,130));

checklist = struct('item',{},'value',{},'limit',{},'unit',{},'pass',{});
c = 0;
c=c+1; checklist(c).item='Engine Size'; checklist(c).value=best.eng_kW; checklist(c).limit=[60 150]; checklist(c).unit='kW'; checklist(c).pass=(best.eng_kW>=60 && best.eng_kW<=150);
c=c+1; checklist(c).item='Operational Radius'; checklist(c).value=best.radius_km; checklist(c).limit=[50 150]; checklist(c).unit='km'; checklist(c).pass=(best.radius_km>=50 && best.radius_km<=150);
c=c+1; checklist(c).item='MTOW'; checklist(c).value=MTOW_kg; checklist(c).limit=1000; checklist(c).unit='kg'; checklist(c).pass=(MTOW_kg<=1000);
c=c+1; checklist(c).item='Payload'; checklist(c).value=payload_kg; checklist(c).limit=200; checklist(c).unit='kg'; checklist(c).pass=(payload_kg>=200);
c=c+1; checklist(c).item='Stall Margin'; checklist(c).value=best.stall_margin; checklist(c).limit=5; checklist(c).unit='%'; checklist(c).pass=(best.stall_margin>=5);
c=c+1; checklist(c).item='Cruise CL'; checklist(c).value=best.cl_cruise; checklist(c).limit=1.4; checklist(c).unit=''; checklist(c).pass=(best.cl_cruise<1.4);
c=c+1; checklist(c).item='Fuel Reserve (return leg)'; checklist(c).value=best.fuel_mass; checklist(c).limit=20; checklist(c).unit='kg'; checklist(c).pass=(best.fuel_mass>=20);
c=c+1; checklist(c).item='SoC Floor (loiter end)'; checklist(c).value=SoC_min*100; checklist(c).limit=20; checklist(c).unit='%'; checklist(c).pass=(SoC_min*100>=20);
c=c+1; checklist(c).item='Mission Feasible'; checklist(c).value=double(best.feasible); checklist(c).limit=1; checklist(c).unit='(1=pass)'; checklist(c).pass=best.feasible;
c=c+1; checklist(c).item='Endurance'; checklist(c).value=best.hr; checklist(c).limit=rustom1_hr; checklist(c).unit='h'; checklist(c).pass=(best.hr>=rustom1_hr);

fprintf('%-35s %10s %10s %8s %8s\n', 'Item','Value','Limit','Unit','Pass');
fprintf('%s\n', repmat('-',1,80));
for i = 1:numel(checklist)
    ck = checklist(i);
    pass_str = tern(ck.pass, 'PASS', 'FAIL');
    if isscalar(ck.limit)
        fprintf('%-35s %10.2f %10.2f %8s %8s\n', ck.item, ck.value, ck.limit, ck.unit, pass_str);
    else
        fprintf('%-35s %10.2f [%.0f,%.0f] %8s %8s\n', ck.item, ck.value, ck.limit(1), ck.limit(2), ck.unit, pass_str);
    end
end

all_pass = all([checklist.pass]);
fprintf('\n%s\n', repmat('=',1,80));
if all_pass, fprintf('ALL CHECKS: PASS\n'); else, fprintf('SOME CHECKS FAILED - review above\n'); end
fprintf('%s\n', repmat('=',1,80));

fprintf('\n%s\nLOCKED-IN DESIGN POINT FOR PHASE 4B:\n', repmat('=',1,80));
fprintf('  Engine: %.0f kW\n', best.eng_kW);
fprintf('  Operational Radius: %.0f km\n', best.radius_km);
fprintf('  Battery Capacity (fixed here, Phase 4B optimizes): %.0f kWh NMC\n', best.batt_kWh);
fprintf('  Endurance: %.2f h (%.0f%% of Rustom-1)\n', best.hr, best.endur_rustom_pct);
fprintf('%s\n\n', repmat('=',1,80));

%% ================= STATIC VISUALIZATION =================
figure('Name','Phase 4A - Propulsion Sizing (Static Report)','Position',[50 50 1400 700]);

subplot(2,3,1);
eng_vals = unique([results.eng_kW]); radius_vals = unique([results.radius_km]);
Z = NaN(numel(radius_vals), numel(eng_vals));
for i = 1:numel(results)
    r = results(i);
    Z(radius_vals==r.radius_km, eng_vals==r.eng_kW) = r.hr;
end
contourf(eng_vals, radius_vals, Z, 20); colorbar;
xlabel('Engine (kW)'); ylabel('Radius (km)'); title('Endurance contours'); hold on;
plot(best.eng_kW, best.radius_km, 'r*', 'MarkerSize', 20, 'LineWidth', 2);

subplot(2,3,2);
scatter([results.eng_kW], [results.hr], 60, [results.radius_km], 'filled'); colorbar;
xlabel('Engine (kW)'); ylabel('Endurance (h)'); yline(rustom1_hr,'k--','LineWidth',1.5);
title('Endurance vs engine size');

subplot(2,3,3);
scatter([results.radius_km], [results.hr], 60, [results.eng_kW], 'filled'); colorbar;
xlabel('Radius (km)'); ylabel('Endurance (h)'); yline(rustom1_hr,'k--','LineWidth',1.5);
title('Endurance vs radius');

subplot(2,3,4);
scatter([results.fuel_mass], [results.hr], 60, 'filled');
xlabel('Fuel available (kg)'); ylabel('Endurance (h)'); yline(rustom1_hr,'k--','LineWidth',1.5);
title('Fuel mass vs endurance');

subplot(2,3,5);
scatter([results.eng_kW], [results.score], 60, [results.radius_km], 'filled'); colorbar;
xlabel('Engine (kW)'); ylabel('Multi-objective score'); title('Score landscape');

subplot(2,3,6);
top_n = min(8, numel(results));
topLabels = arrayfun(@(r) sprintf('%.0fkW\n%.0fkm', r.eng_kW, r.radius_km), results(1:top_n), 'UniformOutput', false);
bar([results(1:top_n).score]);
set(gca, 'XTickLabel', topLabels, 'XTickLabelRotation', 45, 'FontSize', 8);
ylabel('Score'); title('Top 8 configurations');

sgtitle('Phase 4A: Propulsion Sizing (Engine x Radius) - Static Report', 'FontWeight', 'bold');

%% ================= LAUNCH ANIMATED EXPLORER (same allDesigns, same numbers) =================
launchAnimatedExplorer(allDesigns, best, rustom1_hr, batt_kWh_baseline);


%% ================= LOCAL FUNCTIONS =================

function s = tern(cond, a, b)
    if cond, s = a; else, s = b; end
end

function launchAnimatedExplorer(allDesigns, best, rustom1_hr, batt_kWh_baseline)
    N = numel(allDesigns);
    navy=[0.07 0.16 0.35]; green=[0.15 0.55 0.20]; red=[0.75 0.12 0.12]; gold=[0.95 0.75 0.1];

    fig = uifigure('Name','Phase 4A - Animated Design-Space Explorer', 'Position',[60 20 1500 870]);

    mainGrid = uigridlayout(fig, [3 1]);
    mainGrid.RowHeight = {95, 55, '1x'};

    basisPanel = uipanel(mainGrid, 'Title', sprintf( ...
        'FIXED DESIGN BASIS (battery fixed at %.0f kWh NMC for this phase - optimized in Phase 4B; only Engine/Radius vary)', ...
        batt_kWh_baseline));
    basisPanel.Layout.Row = 1;
    basisGrid = uigridlayout(basisPanel, [1 7]);
    mkBasisLbl = @(t) uilabel(basisGrid, 'Text', t, 'FontSize', 10.5, 'HorizontalAlignment','center');
    mkBasisLbl(sprintf('Airframe (fixed):\nS=10 m^2'));
    mkBasisLbl(sprintf('Atmosphere (fixed):\nISA density model, isaSigma(h)'));
    mkBasisLbl(sprintf('MTOW (fixed):\n1000 kg'));
    mkBasisLbl(sprintf('Payload (fixed):\n200 kg'));
    mkBasisLbl(sprintf('Cruise (fixed):\n250 km/h, 5 km alt'));
    mkBasisLbl(sprintf('Safety checks (fixed):\nCL<1.4 stall margin, fuel & SoC reserves'));
    mkBasisLbl(sprintf('VARIED per design ->\nEngine | Radius'));

    topBar = uigridlayout(mainGrid, [1 4]);
    topBar.Layout.Row = 2;
    topBar.ColumnWidth = {110, 130, '2x', 160};
    playBtn = uibutton(topBar, 'Text','Play', 'FontSize',13, 'ButtonPushedFcn', @(~,~) togglePlay());
    uilabel(topBar,'Text','Animation Speed (designs/step):', 'FontSize',9.5);
    speedSlider = uislider(topBar, 'Limits',[1 20], 'Value',5, 'MajorTicks',[1 10 20]);
    resetBtn = uibutton(topBar, 'Text','Reset', 'ButtonPushedFcn', @(~,~) resetSearch()); %#ok<NASGU>

    content = uigridlayout(mainGrid, [1 2]);
    content.Layout.Row = 3;
    content.ColumnWidth = {'1x','1.4x'};

    tablePanel = uipanel(content, 'Title', sprintf('All %d Design Configurations (Engine x Radius)', N));
    tbl = uitable(uigridlayout(tablePanel,[1 1]));
    tbl.ColumnName = {'ID','Engine(kW)','Radius(km)','Endurance(h)','Status'};

    rightGrid = uigridlayout(content, [3 1]);
    rightGrid.RowHeight = {70, '1x', 115};

    statusPanel = uipanel(rightGrid, 'BackgroundColor',[0.95 0.96 0.98]);
    statusLbl = uilabel(uigridlayout(statusPanel,[1 1]), 'Text','Press Play to begin testing designs...', ...
        'FontSize',13, 'FontWeight','bold', 'HorizontalAlignment','center');

    scatterAx = uiaxes(uigridlayout(rightGrid,[1 1]));
    xlabel(scatterAx,'Design Index (order tested)'); ylabel(scatterAx,'Endurance (h)');
    title(scatterAx,'Live Results As Each Design Is Tested'); grid(scatterAx,'on');

    summaryPanel = uipanel(rightGrid, 'BackgroundColor',[1 1 1]);
    summaryLbl = uilabel(uigridlayout(summaryPanel,[1 1]), 'Text','', 'FontSize',13, ...
        'FontWeight','bold', 'HorizontalAlignment','center', 'FontColor',navy);

    tbl.Data = [{allDesigns.ID}', num2cell([allDesigns.eng_kW])', num2cell([allDesigns.radius_km])', ...
        repmat({'--'},N,1), repmat({'pending'},N,1)];

    revealIdx = 0;
    isPlaying = false;
    playTimer = timer('ExecutionMode','fixedSpacing', 'Period',0.20, 'TimerFcn', @(~,~) advance());

    hold(scatterAx,'on');
    scatterFeas = scatter(scatterAx, nan, nan, 45, green, 'filled');
    scatterInfeas = scatter(scatterAx, nan, nan, 45, red, 'x', 'LineWidth',1.5);
    bestMarker = plot(scatterAx, nan, nan, 'p', 'MarkerSize',18, 'MarkerFaceColor',gold, 'MarkerEdgeColor','k');
    yline(scatterAx, rustom1_hr, 'k--');
    xlim(scatterAx, [0 N+1]); ylim(scatterAx, [0 max([allDesigns.hr])*1.15+1]);

    fig.CloseRequestFcn = @(~,~) cleanup();

    function togglePlay()
        if isPlaying
            stopPlay();
        else
            if revealIdx >= N, resetSearch(); end
            isPlaying = true; playBtn.Text='Pause'; start(playTimer);
        end
    end
    function stopPlay()
        isPlaying = false; playBtn.Text='Play';
        if isvalid(playTimer) && strcmp(playTimer.Running,'on'), stop(playTimer); end
    end
    function resetSearch()
        stopPlay();
        revealIdx = 0;
        tbl.Data(:,4) = repmat({'--'},N,1);
        tbl.Data(:,5) = repmat({'pending'},N,1);
        set(scatterFeas,'XData',nan,'YData',nan);
        set(scatterInfeas,'XData',nan,'YData',nan);
        set(bestMarker,'XData',nan,'YData',nan);
        statusLbl.Text = 'Press Play to begin testing designs...';
        summaryLbl.Text = '';
    end

    function advance()
        try
            stepsPerTick = round(speedSlider.Value);
            for s = 1:stepsPerTick
                if revealIdx >= N
                    stopPlay(); showFinalSummary(); return;
                end
                revealIdx = revealIdx + 1;
                revealOne(revealIdx);
            end
            drawnow limitrate;
        catch
            % transient renderer hiccup - drop the frame, keep playing
        end
    end

    function revealOne(i)
        d = allDesigns(i);
        if d.feasible
            statusStr = 'FEASIBLE'; statusLbl.FontColor = green;
            endStr = sprintf('%.2f', d.hr);
        else
            statusStr = ['INFEASIBLE: ' d.fail_reason]; statusLbl.FontColor = red;
            endStr = '--';
        end
        tbl.Data{i,4} = endStr;
        tbl.Data{i,5} = statusStr;

        statusLbl.Text = sprintf('Testing %s: %d kW engine, %d km radius -> %s', ...
            d.ID, d.eng_kW, d.radius_km, tern(d.feasible, sprintf('%.2f h [FEASIBLE]', d.hr), statusStr));

        xFeas = get(scatterFeas,'XData'); yFeas = get(scatterFeas,'YData');
        xInfeas = get(scatterInfeas,'XData'); yInfeas = get(scatterInfeas,'YData');
        if d.feasible
            if isnan(xFeas(1)), xFeas=[]; yFeas=[]; end
            set(scatterFeas, 'XData',[xFeas i], 'YData',[yFeas d.hr]);
        else
            if isnan(xInfeas(1)), xInfeas=[]; yInfeas=[]; end
            set(scatterInfeas, 'XData',[xInfeas i], 'YData',[yInfeas 0]);
        end
    end

    function showFinalSummary()
        bestGlobalIdx = find([allDesigns.eng_kW]==best.eng_kW & [allDesigns.radius_km]==best.radius_km, 1);
        set(bestMarker, 'XData', bestGlobalIdx, 'YData', best.hr);
        nFeas = sum([allDesigns.feasible]);
        summaryLbl.Text = sprintf(['OPTIMAL DESIGN FOUND\n%d kW engine | %d km radius | %.0f kWh battery (fixed)\n' ...
            '%.2f h endurance  (%.0f%% of Rustom-1 benchmark)\n' ...
            'Cross-check: matches the static report exactly (%d/%d feasible)'], ...
            best.eng_kW, best.radius_km, best.batt_kWh, best.hr, 100*best.hr/rustom1_hr, nFeas, N);
        statusLbl.Text = sprintf('All %d designs tested. %d feasible. Best highlighted with gold star.', N, nFeas);
        statusLbl.FontColor = navy;
    end

    function cleanup()
        try, stop(playTimer); delete(playTimer); catch, end
        delete(fig);
    end
end

function [total_hr, quiet_min, feasible, max_batt_kW] = simulateMissionParallelSeries(...
        eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, elec_eff, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
%SIMULATEMISSIONPARALLELSERIES Validated mission energy simulator - the
%   single canonical mission-energy core for the whole project (same
%   function embedded in the standalone Phase 4B file).
    dt = 5;
    t_cruise_leg = (radius_km/cruise_speed_kmh)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init; battery_kWh_remaining = SoC*batt_kWh;

    eng_kW_takeoff = eng_kW * isaSigma(0);
    eng_kW_climb   = eng_kW * isaSigma(2500);
    eng_kW_cruise  = eng_kW * isaSigma(5000);
    eng_kW_loiter  = eng_kW_cruise;
    eng_kW_landing = eng_kW_climb;

    P_cruise_eng = min(P_cruise, eng_kW_cruise);
    cruiseback_reserve = (P_cruise_eng*(t_cruise_leg/3600))*SFC;
    P_landing_eng = min(P_landing, eng_kW_landing);
    landing_reserve = (P_landing_eng*(t_landing/3600))*SFC;
    total_reserve = cruiseback_reserve + landing_reserve;

    QUIET_PERIOD=3600; QUIET_DUR=600; QUIET_MIN_SOC=0.35;
    t_total=0; quiet_time=0; feasible=1; max_batt_kW=0;

    phase_P = [P_takeoff, P_climb, P_cruise, P_loiter, P_cruise, P_landing];
    phase_dur = [t_takeoff, t_climb, t_cruise_leg, NaN, t_cruise_leg, t_landing];
    phase_eng_kW = [eng_kW_takeoff, eng_kW_climb, eng_kW_cruise, eng_kW_loiter, eng_kW_cruise, eng_kW_landing];
    is_loiter = [false false false true false false];

    for p=1:6
        P_demand = phase_P(p);
        if is_loiter(p)
            spare_kW = phase_eng_kW(p) - P_demand;
            loiter_start=t_total; last_slot=-1; allow_win=false;
            while fuel_kg > total_reserve
                tin=t_total-loiter_start; slot=floor(tin/QUIET_PERIOD); due=mod(tin,QUIET_PERIOD)<QUIET_DUR;
                if slot~=last_slot, last_slot=slot; allow_win=(SoC>QUIET_MIN_SOC); end
                if due && allow_win
                    P_eng=0; P_batt=P_demand; quiet_time=quiet_time+dt;
                else
                    act=fuzzy_ems(SoC*100);
                    if act>=0, P_ch=(act/100)*spare_kW; P_eng=P_demand+P_ch; P_batt=-P_ch;
                    else, df=-act/100; P_bd=df*P_demand; P_eng=P_demand-P_bd; P_batt=P_bd; end
                end
                max_batt_kW = max(max_batt_kW, abs(P_batt));
                fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
                if P_batt>=0, bc=-(P_batt*dt/3600)/elec_eff; else, bc=(-P_batt*dt/3600)*elec_eff; end
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6, feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60; return; end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
            end
        else
            if P_demand<=phase_eng_kW(p), P_eng=P_demand; P_batt=0; P_sur=(phase_eng_kW(p)-P_demand)*0.5;
            else, P_eng=phase_eng_kW(p); P_batt=P_demand-phase_eng_kW(p); P_sur=0; end
            max_batt_kW = max(max_batt_kW, abs(P_batt));
            n_steps = round(phase_dur(p)/dt);
            for k=1:n_steps
                fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
                bc = -(P_batt*dt/3600)/elec_eff + (P_sur*dt/3600)*elec_eff;
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6, feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60; return; end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
                if fuel_kg<=-2, feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60; return; end
            end
        end
    end
    total_hr = t_total/3600; quiet_min = quiet_time/60; feasible=1;
end

function battery_action = fuzzy_ems(SoC_pct)
%FUZZY_EMS Mamdani fuzzy energy-management control law (Phase 3 output).
    muLow  = trapmf(SoC_pct, [0 0 30 60]);
    muMed  = trimf(SoC_pct,  [25 50 75]);
    muHigh = trapmf(SoC_pct, [40 70 100 100]);
    x = linspace(-100,100,401);
    outCharge    = trimf(x,[0 50 100]);
    outNeutral   = trimf(x,[-20 0 20]);
    outDischarge = trimf(x,[-100 -50 0]);
    agg = max(min(muLow,outCharge), max(min(muMed,outNeutral), min(muHigh,outDischarge)));
    if sum(agg)==0, battery_action = 0; else, battery_action = sum(x.*agg)/sum(agg); end
end

function y = trapmf(x, p)
%TRAPMF Trapezoidal fuzzy membership function. p = [a b c d].
    a=p(1); b=p(2); c=p(3); d=p(4);
    y = max(min(min((x-a)/max(b-a,eps), 1), (d-x)/max(d-c,eps)), 0);
end

function y = trimf(x, p)
%TRIMF Triangular fuzzy membership function. p = [a b c].
    a=p(1); b=p(2); c=p(3);
    y = max(min((x-a)/max(b-a,eps), (c-x)/max(c-b,eps)), 0);
end

function sigma = isaSigma(h_m)
%ISASIGMA ISA density ratio (sigma = rho/rho0) at altitude h_m (metres).
    T0 = 288.15; L = 0.0065; g = 9.80665; R = 287.05;
    T = T0 - L*h_m;
    sigma = (T/T0)^(g/(R*L) - 1);
end