%% PHASE 4B — INTEGRATED POWER-CORE OPTIMIZATION (Battery + Generator)


clear; clc;

%% ================= INPUTS FROM UPSTREAM PHASES =================
eng_kW = 90; radius_km = 50;                  % Phase 4A design point (unchanged)

MTOW_kg = 1000; payload_kg = 200; airframe_kg = 350; avionics_misc_kg = 75; motor_kg = 25;
specific_engine_mass_kgpkW = 0.8;
engine_mass_kg = eng_kW * specific_engine_mass_kgpkW;
fixed_mass_no_gen_no_batt = payload_kg + airframe_kg + avionics_misc_kg + motor_kg + engine_mass_kg;

SFC = 0.35;
SoC_min = 0.20; SoC_max = 1.00; SoC_init = 1.00;
P_takeoff = 120; P_climb = 89.29; P_cruise = 51.89; P_loiter = 29.59; P_landing = 26.20;
ROC = 5; h_cruise = 5000; t_climb = h_cruise/ROC;
t_takeoff = 15; t_landing = 5*60; cruise_speed_kmh = 250;
rustom1_hr = 10;

V_bus_target = 400;   % DC bus nominal voltage assumption - state as an
                       % assumption in the report; typical for this power class

%% ================= CELL DATABASE (from old Phase 4B, unchanged) =================
chem = struct( ...
    'name',   {'Li-ion NMC (baseline)','Semi-solid','Solid-state','Li-Sulfur (stretch)'}, ...
    'Vcell',  {3.7, 3.8, 3.9, 2.1}, ...
    'Ahcell', {5.0, 8.0, 6.0, 10.0}, ...
    'Cmax',   {3.0, 2.0, 2.5, 1.5}, ...
    'specE',  {150, 320, 350, 400}, ...
    'maturity', {1.0, 0.6, 0.5, 0.4}, ...
    'note',   {'Flight-proven, certified chemistry - only option with an established certification pathway today', ...
               '2026 automotive-first; aviation certification pathway TBD', ...
               'Early cells 2026; aviation qualification ~2030+', ...
               'No FAA/EASA certification standard yet - EASA EPAS 2026 revision (Q4 2026) expected to introduce one'});

capacity_options_kWh = [16 18 20 22 24];

%% ================= GENERATOR DATABASE (from old Phase 4C, unchanged) =================
gen = struct( ...
    'name',        {'AC (PMG + rectifier)', 'DC (wound-field)'}, ...
    'specMass',    {0.28, 0.45}, ...   % kg/kW, generator-only
    'elec_eff',    {0.92, 0.87}, ...   % round-trip electrical efficiency
    'note', {'Brushless, high power density, low maintenance; needs 3-phase rectifier/AC-DC stage', ...
             'Simple direct-DC bus (no rectifier), lower cost/kW; brush wear + arcing risk at altitude'});

%% ================= JOINT 3D MULTI-OBJECTIVE SEARCH =================
results = struct('chem',{},'gen',{},'kWh',{},'Ns',{},'Np',{},'n_cells',{},'V_bus',{}, ...
    'gen_mass',{},'batt_mass',{},'fuel',{},'hr',{},'I_peak',{},'I_max',{},'c_ratio',{},'verdict',{}, ...
    'bms_ok',{},'maturity',{},'score',{});
idx = 0;
seen_configs = containers.Map('KeyType','char','ValueType','logical');

for ig = 1:numel(gen)
    gen_mass_kg = eng_kW * gen(ig).specMass;
    elec_eff = gen(ig).elec_eff;
    fixed_mass_no_batt = fixed_mass_no_gen_no_batt + gen_mass_kg;

    for ic = 1:numel(chem)
        Ns = round(V_bus_target / chem(ic).Vcell);
        V_bus_actual = Ns * chem(ic).Vcell;
        for ib = 1:numel(capacity_options_kWh)
            target_kWh = capacity_options_kWh(ib);
            required_Ah = (target_kWh*1000) / V_bus_actual;
            Np = ceil(required_Ah / chem(ic).Ahcell);

            cfgKey = sprintf('%s_%s_%d_%d', gen(ig).name, chem(ic).name, Ns, Np);
            if isKey(seen_configs, cfgKey), continue; end   % de-dup: different
            seen_configs(cfgKey) = true;                    % capacity targets can round to the same pack

            actual_kWh = (Np*chem(ic).Ahcell*V_bus_actual)/1000;
            batt_mass = (actual_kWh*1000) / chem(ic).specE;
            fuel_mass = MTOW_kg - fixed_mass_no_batt - batt_mass;
            if fuel_mass <= 5, continue; end   % infeasible mass budget

            [hr, ~, feasible_mission, max_batt_kW] = simulateMissionParallelSeries(eng_kW, actual_kWh, radius_km, ...
                fuel_mass, SFC, elec_eff, SoC_min, SoC_max, SoC_init, ...
                P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
                t_climb, t_takeoff, t_landing, cruise_speed_kmh);
            if ~feasible_mission, continue; end

            I_peak = (max_batt_kW*1000) / V_bus_actual;
            I_max_cont = Np * chem(ic).Ahcell * chem(ic).Cmax;
            c_ratio = I_peak / I_max_cont;
            bms_ok = c_ratio <= 0.85;   % 15% safety margin, same philosophy as the Phase 6 BMS monitor
            if c_ratio <= 0.70, verdict = 'NOMINAL';
            elseif c_ratio <= 0.85, verdict = 'CAUTION';
            else, verdict = 'ALARM'; end

            score = (hr/rustom1_hr) - 0.05*(batt_mass/10) + 2.0*chem(ic).maturity;
            if ~bms_ok, score = score - 10; end   % heavy penalty, effectively excludes from "recommended"

            idx = idx+1;
            results(idx).chem=chem(ic).name; results(idx).gen=gen(ig).name;
            results(idx).kWh=actual_kWh; results(idx).Ns=Ns; results(idx).Np=Np;
            results(idx).n_cells=Ns*Np; results(idx).V_bus=V_bus_actual;
            results(idx).gen_mass=gen_mass_kg; results(idx).batt_mass=batt_mass;
            results(idx).fuel=fuel_mass; results(idx).hr=hr; results(idx).I_peak=I_peak; results(idx).I_max=I_max_cont;
            results(idx).c_ratio=c_ratio; results(idx).verdict=verdict; results(idx).bms_ok=bms_ok;
            results(idx).maturity=chem(ic).maturity; results(idx).score=score;
        end
    end
end

[~, order] = sort([results.score], 'descend');
results = results(order);

%% ================= PRINT RANKED TABLE (TOP 12) =================
fprintf('\n%-24s %-22s %6s %8s %6s %7s %7s %7s %6s %9s %8s\n', ...
    'Chemistry','Generator','kWh','NsxNp','V_bus','Mass','Fuel','Hr','C%%','Verdict','Score');
fprintf('%s\n', repmat('-',1,120));
for i = 1:min(12,numel(results))
    r = results(i);
    fprintf('%-24s %-22s %6.1f %4dx%-3d %6.0f %7.1f %7.1f %7.2f %6.0f %9s %8.3f\n', ...
        r.chem, r.gen, r.kWh, r.Ns, r.Np, r.V_bus, r.batt_mass+r.gen_mass, r.fuel, r.hr, ...
        100*r.c_ratio, r.verdict, r.score);
end

%% ================= FOUR RECOMMENDATIONS (never conflated) =================
best_overall = results(1);

nmc_mask = strcmp({results.chem}, 'Li-ion NMC (baseline)');
nmc_results = results(nmc_mask);
best_flightready = nmc_results(1);

ac_mask = strcmp({results.gen}, 'AC (PMG + rectifier)');
best_ac = results(find(ac_mask,1));
dc_mask = strcmp({results.gen}, 'DC (wound-field)');
best_dc = results(find(dc_mask,1));

fprintf('\n=== RECOMMENDATION 1: BEST OVERALL (any chemistry maturity, any generator) ===\n');
print_rec(best_overall, rustom1_hr);

fprintf('\n=== RECOMMENDATION 2: BEST FLIGHT-READY TODAY (certified chemistry only) ===\n');
print_rec(best_flightready, rustom1_hr);

fprintf('\n=== RECOMMENDATION 3: BEST WITH AC GENERATOR ===\n');
print_rec(best_ac, rustom1_hr);

fprintf('\n=== RECOMMENDATION 4: BEST WITH DC GENERATOR ===\n');
print_rec(best_dc, rustom1_hr);

fprintf('\nGenerator architecture interaction (chemistry x generator matrix):\n');
fprintf('  Best-with-AC endurance: %.2f h   |   Best-with-DC endurance: %.2f h   |   Delta: %.2f h\n', ...
    best_ac.hr, best_dc.hr, best_ac.hr - best_dc.hr);
fprintf('  DC stays compressed toward a lower ceiling regardless of which chemistry pairs with it.\n');
fprintf('NOTE (best-overall chemistry maturity): %s\n\n', chem(strcmp({chem.name}, best_overall.chem)).note);

%% ================= VISUALIZATION =================
figure('Name','Phase 4B - Integrated Power-Core Optimization (Battery + Generator)', 'Position',[60 40 1450 820]);
set(0,'DefaultAxesFontName','Helvetica','DefaultAxesFontSize',10,'DefaultTextFontName','Helvetica');

% Panel 1 - ranked bar, BMS-colored, clean labels
subplot(2,2,1);
topN = min(8, numel(results));
scoreVals = [results(1:topN).score];
shortChem = @(s) strrep(strrep(strrep(s,' (baseline)',''),' (stretch)',''),'Li-ion ','');
labels = arrayfun(@(r) sprintf('%s\n%s  |  %.0f kWh', shortChem(r.chem), strtok(r.gen), r.kWh), ...
    results(1:topN), 'UniformOutput', false);
bcolors = zeros(topN,3);
for i=1:topN
    if strcmp(results(i).verdict,'NOMINAL'),   bcolors(i,:)=[0.18 0.62 0.34];
    elseif strcmp(results(i).verdict,'CAUTION'), bcolors(i,:)=[0.91 0.60 0.10];
    else, bcolors(i,:)=[0.82 0.22 0.20]; end
end
b = bar(scoreVals,'FaceColor','flat','EdgeColor','none','BarWidth',0.65); b.CData = bcolors;
set(gca,'XTickLabel',labels,'XTickLabelRotation',28,'FontSize',8.5,'Box','off','TickDir','out','YGrid','on','XGrid','off');
ylabel('Multi-objective score','FontWeight','bold');
title('Design-Space Ranking  (green = BMS NOMINAL  |  amber = CAUTION)','FontSize',10,'FontWeight','bold');
hold on;
patch(nan,nan,[0.18 0.62 0.34],'EdgeColor','none','DisplayName','NOMINAL');
patch(nan,nan,[0.91 0.60 0.10],'EdgeColor','none','DisplayName','CAUTION');
legend('Location','northeast','FontSize',8,'Box','off');

% Panel 2 - mass-endurance scatter
subplot(2,2,2);
scatter([results.batt_mass]+[results.gen_mass],[results.hr],60,[results.maturity], ...
    'filled','MarkerEdgeColor','none','MarkerFaceAlpha',0.85);
colormap(gca,'cool'); cb=colorbar;
cb.Label.String='Chemistry maturity  (1 = certified today)'; cb.Label.FontWeight='bold'; cb.TickDirection='out';
hold on;
yl = yline(rustom1_hr,'--','Color',[0.3 0.3 0.3],'LineWidth',1.4,'DisplayName','Rustom-1  (10 h benchmark)');
hFR = plot(best_flightready.batt_mass+best_flightready.gen_mass, best_flightready.hr, ...
    's','MarkerSize',11,'MarkerFaceColor',[0.20 0.47 0.80],'MarkerEdgeColor','k','LineWidth',1.2,'DisplayName','Flight-ready selection');
hBO = plot(best_overall.batt_mass+best_overall.gen_mass, best_overall.hr, ...
    'p','MarkerSize',15,'MarkerFaceColor',[1 0.82 0],'MarkerEdgeColor','k','LineWidth',1.2,'DisplayName','Best-overall selection');
legend([yl hFR hBO],'Location','northeast','FontSize',8.5,'Box','off');
xlabel('Battery + generator mass  (kg)','FontWeight','bold');
ylabel('Endurance  (h)','FontWeight','bold');
set(gca,'Box','off','TickDir','out','YGrid','on','XGrid','off');
title('Mass-Endurance Trade  —  All Feasible Configurations','FontSize',10,'FontWeight','bold');

% Panel 3 - grouped bar by chemistry x generator
subplot(2,2,3);
chem_names_list = {chem.name};
chem_short = cellfun(@(s) strrep(strrep(strrep(s,' (baseline)',''),' (stretch)',''),'Li-ion ',''), ...
    chem_names_list,'UniformOutput',false);
best_by_chem_gen = nan(numel(chem_names_list), numel(gen));
for icx = 1:numel(chem_names_list)
    for igx = 1:numel(gen)
        m = strcmp({results.chem}, chem_names_list{icx}) & strcmp({results.gen}, gen(igx).name);
        if any(m), best_by_chem_gen(icx,igx) = max([results(m).hr]); end
    end
end
bg = bar(best_by_chem_gen,'grouped','EdgeColor','none','BarWidth',0.72);
bg(1).FaceColor=[0.20 0.47 0.80]; bg(2).FaceColor=[0.78 0.38 0.18];
set(gca,'XTickLabel',chem_short,'XTickLabelRotation',15,'FontSize',9,'Box','off','TickDir','out','YGrid','on','XGrid','off');
hold on;
yline(rustom1_hr,'--','Color',[0.3 0.3 0.3],'LineWidth',1.4,'HandleVisibility','off');
text(0.55, rustom1_hr+0.4, 'Rustom-1  10 h','FontSize',8,'Color',[0.3 0.3 0.3]);
legend({'AC  (PMG + rectifier)','DC  (wound-field)'},'Location','best','FontSize',8.5,'Box','off');
ylabel('Best endurance  (h)','FontWeight','bold');
title('Generator Architecture Impact Across All Chemistries','FontSize',10,'FontWeight','bold');

% Panel 4 - styled recommendation card
subplot(2,2,4); axis off;
recData = {'Best Overall',                              best_overall; ...
           'Best Flight-Ready Today  (NMC only)',       best_flightready; ...
           'Best with AC Generator',                    best_ac; ...
           'Best with DC Generator',                    best_dc};
recColors = {[0.91 0.60 0.10]; [0.20 0.47 0.80]; [0.20 0.47 0.80]; [0.78 0.38 0.18]};
recNote   = {'Any chemistry / generator  (exploratory ceiling)'; ...
             'Certified chemistry  —  the headline design'; ...
             'AC architecture confirmed dominant'; ...
             'DC architecture penalty quantified'};
title('Design Recommendations','FontSize',12,'FontWeight','bold');
ypos = 0.87; dy = 0.215;
for k = 1:4
    r = recData{k,2};
    col = recColors{k};
    text(0.03, ypos, recData{k,1}, 'Units','normalized', ...
        'FontSize',9,'FontWeight','bold','Color',col,'VerticalAlignment','top');
    mainTxt = sprintf('%s  |  %s  |  %.1f kWh  |  %.1f kg  |  %.2f h  (%.0f%% of Rustom-1)', ...
        r.chem, strtok(r.gen), r.kWh, r.batt_mass+r.gen_mass, r.hr, 100*r.hr/rustom1_hr);
    text(0.03, ypos-0.065, mainTxt, 'Units','normalized','FontSize',8,'Color',[0.15 0.15 0.15]);
    verdTxt = sprintf('BMS: %s  —  %s', r.verdict, recNote{k});
    text(0.03, ypos-0.115, verdTxt, 'Units','normalized','FontSize',7.5,'Color',[0.45 0.45 0.45]);
    line([0.02 0.98],[ypos-0.145 ypos-0.145],'Color',[0.82 0.85 0.90],'LineWidth',0.8);   % FIX: line() has no 'Units' property (that's text/annotation only) - axes already defaults to [0 1] limits here, so plain data coords work
    ypos = ypos - dy;
end

%% ================= LOCAL FUNCTIONS =================
function print_rec(r, rustom1_hr)
    fprintf('%s | %s | %.1f kWh (%dx%d cells, %.0fV bus) | %.1f kg (batt+gen) | %.2f h (%.0f%% of Rustom-1) | BMS: %s\n', ...
        r.chem, r.gen, r.kWh, r.Ns, r.Np, r.V_bus, r.batt_mass+r.gen_mass, r.hr, ...
        100*r.hr/rustom1_hr, r.verdict);
end

%% ================= EMBEDDED LOCAL FUNCTIONS (standalone, no addpath) =================
function [total_hr, quiet_min, feasible, max_batt_kW] = simulateMissionParallelSeries(...
        eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, elec_eff, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
%SIMULATEMISSIONPARALLELSERIES Validated mission energy simulator - the
%   single canonical mission-energy core for the whole project (same
%   function embedded in Phase 4A and Phase 4C).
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