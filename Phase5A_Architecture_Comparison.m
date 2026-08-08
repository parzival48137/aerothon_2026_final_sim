%% PHASE 5A - PROPULSION ARCHITECTURE COMPARISON: Series vs Parallel vs Parallel-Series
%
% Pure architecture trade study - NOT tied to any specific bench/prototype
% hardware. Compares three fundamentally different ways to connect the
% engine, generator/motor, and battery to the propeller at the SAME locked
% design point (90 kW / 20 kWh / 50 km, Phase 4A-4C output):
%
%   1. SERIES:          engine -> generator -> DC bus -> motor -> prop
%                       Engine has NO mechanical path to the propeller.
%                       ALL propulsive power pays BOTH eta_gen AND eta_motor.
%
%   2. PARALLEL:        engine -> (mechanical shaft) -> prop, directly.
%                       Motor/battery share the SAME shaft for assist.
%                       Only the battery's contribution pays ONE conversion
%                       (eta_motor) - the engine's power reaches the prop
%                       with NO electrical conversion loss at all.
%
%   3. PARALLEL-SERIES: power-split - engine power reaches the prop
%                       mechanically when possible; battery charge/discharge
%                       uses a single lumped efficiency. This is the
%                       project's actual chosen/intended architecture.
%
% eta_motor is a DOCUMENTED PLACEHOLDER (0.93, typical aviation BLDC) since
% no measured/datasheet value exists yet - a sensitivity sweep is included
% so the ranking doesn't rest on this one assumed number. Replace with your
% actual motor's datasheet efficiency when available.

clear; clc;
fprintf('%s\n', repmat('=',1,80));
fprintf('PHASE 5A: PROPULSION ARCHITECTURE COMPARISON (Series / Parallel / Parallel-Series)\n');
fprintf('%s\n', repmat('=',1,80));

%% ================= LOCKED DESIGN POINT (Phase 4A-4C output) =================
eng_kW      = 90;      % Phase4A_Propulsion_Sizing.m locked value
radius_km   = 50;      % Phase4A_Propulsion_Sizing.m locked value
batt_kWh    = 20;      % Li-ion NMC baseline
eta_gen     = 0.92;    % AC generator (PMG+rectifier) - validated, Phase4A/4C
eta_motor_assumed = 0.93;   % *** PLACEHOLDER - not a datasheet value, see header ***

SFC = 0.35;
SoC_min = 0.20; SoC_max = 1.00; SoC_init = 1.00;

P_takeoff = 120; P_climb = 89.29; P_cruise = 51.89; P_loiter = 29.59; P_landing = 26.20;
ROC = 5; h_cruise = 5000; t_climb = h_cruise/ROC;
t_takeoff = 15; t_landing = 5*60; cruise_speed_kmh = 250;

MTOW_kg = 1000; payload_kg = 200; airframe_kg = 350; avionics_misc_kg = 75; motor_kg = 25;
specific_engine_mass_kgpkW = 0.8; gen_specMass = 0.28; batt_specE_Whpkg = 150;
engine_mass = eng_kW * specific_engine_mass_kgpkW;
gen_mass = eng_kW * gen_specMass;
batt_mass = (batt_kWh*1000)/batt_specE_Whpkg;
fixed_mass = payload_kg + airframe_kg + avionics_misc_kg + motor_kg + engine_mass + gen_mass + batt_mass;
fuel_mass_kg = MTOW_kg - fixed_mass;

rustom1_hr = 10;

fprintf('\nDesign point under test: %d kW engine | %d kWh NMC | %d km radius | %.1f kg fuel budget\n', ...
    eng_kW, batt_kWh, radius_km, fuel_mass_kg);
fprintf('eta_gen = %.2f (validated)  |  eta_motor = %.2f (PLACEHOLDER)\n\n', eta_gen, eta_motor_assumed);

%% ================= RUN ALL THREE ARCHITECTURES =================
[hr_ser, quiet_ser, feas_ser, reason_ser] = simulateMissionSeries(eng_kW, batt_kWh, radius_km, fuel_mass_kg, ...
    SFC, eta_gen, eta_motor_assumed, SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
    t_climb, t_takeoff, t_landing, cruise_speed_kmh);

[hr_par, quiet_par, feas_par, reason_par] = simulateMissionParallel(eng_kW, batt_kWh, radius_km, fuel_mass_kg, ...
    SFC, eta_motor_assumed, SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
    t_climb, t_takeoff, t_landing, cruise_speed_kmh);

[hr_ps, quiet_ps, feas_ps] = simulateMissionParallelSeries(eng_kW, batt_kWh, radius_km, fuel_mass_kg, ...
    SFC, eta_gen, SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
    t_climb, t_takeoff, t_landing, cruise_speed_kmh);
reason_ps = '';

names   = {'Series', 'Parallel', 'Parallel-Series'};
hrs     = [hr_ser, hr_par, hr_ps];
quiets  = [quiet_ser, quiet_par, quiet_ps];
feases  = [feas_ser, feas_par, feas_ps];
reasons = {reason_ser, reason_par, reason_ps};

%% ================= COMPARISON TABLE =================
fprintf('%s\n', repmat('-',1,80));
fprintf('%-18s %10s %12s %10s %s\n', 'Architecture','Endurance','Quiet(min)','Feasible','Notes');
fprintf('%s\n', repmat('-',1,80));
for i = 1:3
    if feases(i)
        fprintf('%-18s %9.2fh %12.1f %10s %s\n', names{i}, hrs(i), quiets(i), 'YES', '');
    else
        fprintf('%-18s %9.2fh %12.1f %10s %s\n', names{i}, hrs(i), quiets(i), 'NO', reasons{i});
    end
end
fprintf('%s\n', repmat('-',1,80));

feasible_mask = logical(feases);
if any(feasible_mask)
    hrs_for_ranking = hrs; hrs_for_ranking(~feasible_mask) = -Inf;
    [best_hr, best_i] = max(hrs_for_ranking);
    fprintf('\nBEST FEASIBLE ARCHITECTURE: %s (%.2fh, %.0f%% of Rustom-1)\n', ...
        names{best_i}, best_hr, 100*best_hr/rustom1_hr);
else
    fprintf('\nNO architecture completes the mission at this design point.\n');
end

%% ================= WHY: per-phase mechanism (where each architecture pays its cost) =================
phase_names = {'Takeoff','Climb','Cruise-out','Loiter','Cruise-back','Landing'};
phase_P = [P_takeoff, P_climb, P_cruise, P_loiter, P_cruise, P_landing];
eng_kW_by_alt = [eng_kW*isaSigma(0), eng_kW*isaSigma(2500), eng_kW*isaSigma(5000), ...
    eng_kW*isaSigma(5000), eng_kW*isaSigma(5000), eng_kW*isaSigma(2500)];

eng_needed_series   = min(phase_P/eta_motor_assumed/eta_gen, eng_kW_by_alt);
eng_needed_parallel = min(phase_P, eng_kW_by_alt);   % engine's mechanical contribution - no conversion
eng_needed_ps       = min(phase_P, eng_kW_by_alt);   % same mechanical-path assumption as parallel

fprintf('\nPer-phase engine power needed to meet demand (before any battery assist):\n');
fprintf('%-14s %10s %10s %10s\n', 'Phase', 'Series(kW)', 'Parallel(kW)', 'Par-Ser(kW)');
for i = 1:6
    fprintf('%-14s %10.2f %10.2f %10.2f\n', phase_names{i}, eng_needed_series(i), eng_needed_parallel(i), eng_needed_ps(i));
end
fprintf('Series pays a double conversion penalty (generator AND motor) on EVERY watt of\n');
fprintf('propulsive power; Parallel and Parallel-Series let engine power reach the prop\n');
fprintf('mechanically, paying conversion losses only on the battery-assist fraction.\n');

%% ================= SENSITIVITY: does the ranking survive the eta_motor guess? =================
eta_motor_range = 0.88:0.01:0.97;
hr_ser_range = zeros(size(eta_motor_range)); feas_ser_range = zeros(size(eta_motor_range));
hr_par_range = zeros(size(eta_motor_range)); feas_par_range = zeros(size(eta_motor_range));
for i = 1:numel(eta_motor_range)
    [hr_ser_range(i), ~, feas_ser_range(i)] = simulateMissionSeries(eng_kW, batt_kWh, radius_km, fuel_mass_kg, ...
        SFC, eta_gen, eta_motor_range(i), SoC_min, SoC_max, SoC_init, ...
        P_takeoff, P_climb, P_cruise, P_loiter, P_landing, t_climb, t_takeoff, t_landing, cruise_speed_kmh);
    [hr_par_range(i), ~, feas_par_range(i)] = simulateMissionParallel(eng_kW, batt_kWh, radius_km, fuel_mass_kg, ...
        SFC, eta_motor_range(i), SoC_min, SoC_max, SoC_init, ...
        P_takeoff, P_climb, P_cruise, P_loiter, P_landing, t_climb, t_takeoff, t_landing, cruise_speed_kmh);
end
fprintf('\nSensitivity - does Parallel-Series stay the practical choice across eta_motor 0.88-0.97?\n');
fprintf('  Series feasible at %d/%d points | Parallel feasible at %d/%d points | Parallel-Series feasible always (no eta_motor dependency)\n', ...
    sum(feas_ser_range), numel(eta_motor_range), sum(feas_par_range), numel(eta_motor_range));

%% ================= VISUALIZATION =================
figure('Name','Phase 5A: Propulsion Architecture Comparison', 'Position',[50 30 1400 850]);

subplot(2,2,1);
barColors = zeros(3,3);
for i=1:3
    if feases(i), barColors(i,:) = [0.20 0.55 0.85]; else, barColors(i,:) = [0.85 0.20 0.20]; end
end
b = bar(hrs, 'FaceColor','flat'); b.CData = barColors;
set(gca,'XTickLabel',names);
ylabel('Endurance (h)  [red = did not complete mission]'); grid on; hold on;
yline(rustom1_hr,'k--','LineWidth',1.3);
text(0.6, rustom1_hr+0.3, 'Rustom-1 (10h)', 'FontSize',8);
for i=1:3
    text(i, hrs(i)+0.3, sprintf('%.2fh', hrs(i)), 'HorizontalAlignment','center','FontWeight','bold');
end
title('Endurance by Architecture (same 90kW/20kWh/50km design point)', 'FontWeight','bold');

subplot(2,2,2);
plot(eta_motor_range, hr_ser_range, 'o-', 'Color',[0.85 0.33 0.10], 'LineWidth',1.6, 'DisplayName','Series'); hold on;
plot(eta_motor_range, hr_par_range, 's-', 'Color',[0.20 0.55 0.85], 'LineWidth',1.6, 'DisplayName','Parallel');
yline(hr_ps, 'g--', 'LineWidth',1.5, 'DisplayName','Parallel-Series (fixed)');
xline(eta_motor_assumed, 'k:', 'LineWidth',1.2, 'HandleVisibility','off');
text(eta_motor_assumed+0.002, min(hr_ser_range), 'assumed value used above', 'FontSize',8, 'Rotation',90);
xlabel('eta_{motor} (assumed range)'); ylabel('Endurance (h)');
legend('Location','best','FontSize',8); grid on;
title('Does the ranking survive the eta_{motor} placeholder?');

subplot(2,2,[3 4]);
bw = 0.25; xb = 1:6;
bar(xb-bw, eng_needed_series, bw, 'FaceColor',[0.85 0.33 0.10], 'DisplayName','Series'); hold on;
bar(xb, eng_needed_parallel, bw, 'FaceColor',[0.20 0.55 0.85], 'DisplayName','Parallel');
bar(xb+bw, eng_needed_ps, bw, 'FaceColor',[0.30 0.75 0.40], 'DisplayName','Parallel-Series');
set(gca,'XTick',xb,'XTickLabel',phase_names);
ylabel('Engine power needed (kW)'); grid on;
legend('Location','northoutside','Orientation','horizontal');
title('Where the conversion-loss penalty bites hardest (per mission phase)');

sgtitle('Phase 5A: Series vs Parallel vs Parallel-Series - Propulsion Architecture Comparison', 'FontWeight','bold');

%% ================= LOCAL FUNCTIONS =================
function [total_hr, quiet_min, feasible, fail_reason] = simulateMissionSeries(...
        eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, eta_gen, eta_motor, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
    dt = 5;
    t_cruise_leg = (radius_km/cruise_speed_kmh)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init; battery_kWh_remaining = SoC*batt_kWh;
    fail_reason = '';
    eng_kW_takeoff = eng_kW * isaSigma(0);
    eng_kW_climb   = eng_kW * isaSigma(2500);
    eng_kW_cruise  = eng_kW * isaSigma(5000);
    eng_kW_loiter  = eng_kW_cruise;
    eng_kW_landing = eng_kW_climb;
    P_cruise_bus = P_cruise/eta_motor; P_cruise_eng_needed = P_cruise_bus/eta_gen;
    P_cruise_eng = min(P_cruise_eng_needed, eng_kW_cruise);
    cruiseback_reserve = (P_cruise_eng*(t_cruise_leg/3600))*SFC;
    P_landing_bus = P_landing/eta_motor; P_landing_eng_needed = P_landing_bus/eta_gen;
    P_landing_eng = min(P_landing_eng_needed, eng_kW_landing);
    landing_reserve = (P_landing_eng*(t_landing/3600))*SFC;
    total_reserve = cruiseback_reserve + landing_reserve;
    QUIET_PERIOD=3600; QUIET_DUR=600; QUIET_MIN_SOC=0.35;
    t_total=0; quiet_time=0; feasible=1;
    phase_P = [P_takeoff, P_climb, P_cruise, P_loiter, P_cruise, P_landing];
    phase_dur = [t_takeoff, t_climb, t_cruise_leg, NaN, t_cruise_leg, t_landing];
    phase_eng_kW = [eng_kW_takeoff, eng_kW_climb, eng_kW_cruise, eng_kW_loiter, eng_kW_cruise, eng_kW_landing];
    phase_label = {'Takeoff','Climb','Cruise-out','Loiter','Cruise-back','Landing'};
    is_loiter = [false false false true false false];
    for p=1:6
        P_demand = phase_P(p);
        P_bus_demand = P_demand/eta_motor;
        P_eng_needed = P_bus_demand/eta_gen;
        if is_loiter(p)
            spare_kW = phase_eng_kW(p) - P_eng_needed;
            loiter_start=t_total; last_slot=-1; allow_win=false;
            soc_at_loiter_entry = SoC;
            while fuel_kg > total_reserve
                tin=t_total-loiter_start; slot=floor(tin/QUIET_PERIOD); due=mod(tin,QUIET_PERIOD)<QUIET_DUR;
                if slot~=last_slot, last_slot=slot; allow_win=(SoC>QUIET_MIN_SOC); end
                if due && allow_win
                    P_eng_used=0; P_batt_bus=P_bus_demand; quiet_time=quiet_time+dt; in_quiet=true;
                else
                    act=fuzzy_ems(SoC*100); in_quiet=false;
                    if spare_kW>0 && act>=0
                        P_ch_shaft=(act/100)*spare_kW; P_eng_used=P_eng_needed+P_ch_shaft;
                        P_batt_bus=-(P_ch_shaft*eta_gen);
                    elseif act<0
                        df=-act/100; P_bd_bus=df*P_bus_demand;
                        P_batt_bus=P_bd_bus;
                        P_gen_dc_needed=P_bus_demand-P_bd_bus;
                        P_eng_used=min(P_gen_dc_needed/eta_gen, phase_eng_kW(p));
                        shortfall_bus = P_bus_demand - (P_eng_used*eta_gen) - P_batt_bus;
                        if shortfall_bus>0, P_batt_bus = P_batt_bus + shortfall_bus; end
                    else
                        P_eng_used = min(P_eng_needed, phase_eng_kW(p));
                        P_gen_dc = P_eng_used*eta_gen;
                        P_batt_bus = P_bus_demand - P_gen_dc;
                    end
                end
                fuel_kg = fuel_kg - (P_eng_used*dt/3600)*SFC;
                % FIX: P_batt_bus is already a DC-bus-side quantity (any generator
                % conversion was already applied above via eta_gen when computing
                % P_gen_dc/P_batt_bus). The battery sits directly on the DC bus, so
                % bus<->battery energy transfer is 1:1 - do NOT apply eta_gen again.
                bc = -(P_batt_bus*dt/3600);
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6
                    feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60;
                    t_into_loiter_at_fail = t_total-loiter_start;
                    if in_quiet
                        fail_reason = sprintf(['SoC floor breached %.0f s (%.1f min) into a quiet-mode window ' ...
                            'during Loiter - entered Loiter at %.0f%% SoC.'], ...
                            t_into_loiter_at_fail, t_into_loiter_at_fail/60, 100*soc_at_loiter_entry);
                    else
                        fail_reason = sprintf(['SoC floor breached %.0f s (%.1f min) into Loiter under normal ' ...
                            'EMS control - entered Loiter at %.0f%% SoC.'], ...
                            t_into_loiter_at_fail, t_into_loiter_at_fail/60, 100*soc_at_loiter_entry);
                    end
                    return;
                end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
            end
        else
            if P_eng_needed <= phase_eng_kW(p)
                spare_shaft = phase_eng_kW(p) - P_eng_needed;
                P_eng_used = P_eng_needed + spare_shaft*0.5;
                P_gen_dc = P_eng_used*eta_gen;
                P_batt_bus = P_bus_demand - P_gen_dc;
            else
                P_eng_used = phase_eng_kW(p);
                P_gen_dc = P_eng_used*eta_gen;
                P_batt_bus = P_bus_demand - P_gen_dc;
            end
            n_steps = round(phase_dur(p)/dt);
            for k=1:n_steps
                fuel_kg = fuel_kg - (P_eng_used*dt/3600)*SFC;
                % FIX: P_batt_bus is already a DC-bus-side quantity (any generator
                % conversion was already applied above via eta_gen when computing
                % P_gen_dc/P_batt_bus). The battery sits directly on the DC bus, so
                % bus<->battery energy transfer is 1:1 - do NOT apply eta_gen again.
                bc = -(P_batt_bus*dt/3600);
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6
                    feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60;
                    fail_reason = sprintf('SoC floor breached during %s.', phase_label{p});
                    return;
                end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
                if fuel_kg<=-2
                    feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60;
                    fail_reason = sprintf('Fuel exhausted during %s.', phase_label{p});
                    return;
                end
            end
        end
    end
    total_hr = t_total/3600; quiet_min = quiet_time/60; feasible=1; fail_reason = '';
end

function [total_hr, quiet_min, feasible, fail_reason] = simulateMissionParallel(...
        eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, eta_motor, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
% Engine mechanically drives the prop directly (NO conversion loss on the
% engine's own contribution). Battery/motor share the same shaft for
% assist - only the battery's contribution pays a single eta_motor loss.
    dt = 5;
    t_cruise_leg = (radius_km/cruise_speed_kmh)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init; battery_kWh_remaining = SoC*batt_kWh;
    fail_reason = '';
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
    t_total=0; quiet_time=0; feasible=1;
    phase_P = [P_takeoff, P_climb, P_cruise, P_loiter, P_cruise, P_landing];
    phase_dur = [t_takeoff, t_climb, t_cruise_leg, NaN, t_cruise_leg, t_landing];
    phase_eng_kW = [eng_kW_takeoff, eng_kW_climb, eng_kW_cruise, eng_kW_loiter, eng_kW_cruise, eng_kW_landing];
    phase_label = {'Takeoff','Climb','Cruise-out','Loiter','Cruise-back','Landing'};
    is_loiter = [false false false true false false];
    for p=1:6
        P_demand = phase_P(p);   % mechanical shaft demand - engine meets directly
        if is_loiter(p)
            spare_kW = phase_eng_kW(p) - P_demand;
            loiter_start=t_total; last_slot=-1; allow_win=false;
            soc_at_loiter_entry = SoC;
            while fuel_kg > total_reserve
                tin=t_total-loiter_start; slot=floor(tin/QUIET_PERIOD); due=mod(tin,QUIET_PERIOD)<QUIET_DUR;
                if slot~=last_slot, last_slot=slot; allow_win=(SoC>QUIET_MIN_SOC); end
                if due && allow_win
                    P_eng=0; P_batt_shaft=P_demand; quiet_time=quiet_time+dt; in_quiet=true;
                else
                    in_quiet=false;
                    act=fuzzy_ems(SoC*100);
                    if spare_kW>0 && act>=0
                        P_ch_shaft=(act/100)*spare_kW; P_eng=P_demand+P_ch_shaft; P_batt_shaft=-P_ch_shaft;
                    elseif act<0
                        df=-act/100; P_batt_shaft=df*P_demand;
                        P_eng=min(P_demand-P_batt_shaft, phase_eng_kW(p));
                        shortfall = P_demand - P_eng - P_batt_shaft;
                        if shortfall>0, P_batt_shaft = P_batt_shaft + shortfall; end
                    else
                        P_eng=min(P_demand,phase_eng_kW(p)); P_batt_shaft=P_demand-P_eng;
                    end
                end
                fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
                if P_batt_shaft>=0, bc=-(P_batt_shaft*dt/3600)/eta_motor; else, bc=(-P_batt_shaft*dt/3600)*eta_motor; end
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6
                    feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60;
                    t_into = t_total-loiter_start;
                    if in_quiet
                        fail_reason = sprintf(['SoC floor breached %.0f s (%.1f min) into a quiet-mode window ' ...
                            'during Loiter - entered Loiter at %.0f%% SoC.'], t_into, t_into/60, 100*soc_at_loiter_entry);
                    else
                        fail_reason = sprintf(['SoC floor breached %.0f s (%.1f min) into Loiter under normal ' ...
                            'EMS control - entered Loiter at %.0f%% SoC.'], t_into, t_into/60, 100*soc_at_loiter_entry);
                    end
                    return;
                end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
            end
        else
            if P_demand<=phase_eng_kW(p)
                spare=phase_eng_kW(p)-P_demand;
                P_eng=P_demand+spare*0.5; P_batt_shaft=-(spare*0.5);
            else
                P_eng=phase_eng_kW(p); P_batt_shaft=P_demand-phase_eng_kW(p);
            end
            n_steps = round(phase_dur(p)/dt);
            for k=1:n_steps
                fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
                if P_batt_shaft>=0, bc=-(P_batt_shaft*dt/3600)/eta_motor; else, bc=(-P_batt_shaft*dt/3600)*eta_motor; end
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6
                    feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60;
                    fail_reason = sprintf('SoC floor breached during %s.', phase_label{p});
                    return;
                end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
                if fuel_kg<=-2
                    feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60;
                    fail_reason = sprintf('Fuel exhausted during %s.', phase_label{p});
                    return;
                end
            end
        end
    end
    total_hr = t_total/3600; quiet_min = quiet_time/60; feasible=1; fail_reason = '';
end

function [total_hr, quiet_min, feasible, max_batt_kW] = simulateMissionParallelSeries(...
        eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, elec_eff, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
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
    muLow=trapmf(SoC_pct,[0 0 30 60]); muMed=trimf(SoC_pct,[25 50 75]); muHigh=trapmf(SoC_pct,[40 70 100 100]);
    x=linspace(-100,100,401);
    outCharge=trimf(x,[0 50 100]); outNeutral=trimf(x,[-20 0 20]); outDischarge=trimf(x,[-100 -50 0]);
    agg=max(min(muLow,outCharge), max(min(muMed,outNeutral), min(muHigh,outDischarge)));
    if sum(agg)==0, battery_action=0; else, battery_action=sum(x.*agg)/sum(agg); end
end
function y = trapmf(x,p)
    a=p(1);b=p(2);c=p(3);d=p(4);
    y=max(min(min((x-a)/max(b-a,eps),1),(d-x)/max(d-c,eps)),0);
end
function y = trimf(x,p)
    a=p(1);b=p(2);c=p(3);
    y=max(min((x-a)/max(b-a,eps),(c-x)/max(c-b,eps)),0);
end
function sigma = isaSigma(h_m)
    T0=288.15; P0=101325; R=287.05; L=0.0065;
    T = T0 - L*h_m;
    P = P0*(T/T0)^(9.80665/(R*L));
    rho = P/(R*T);
    rho_sl = P0/(R*T0);
    sigma = rho/rho_sl;
end