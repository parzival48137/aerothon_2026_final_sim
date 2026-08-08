%% Day 2 (v2): ISR Mission Energy Simulation - Loiter-Maximized Structure


clear; clc;
fprintf('%s\n', repmat('*',1,78));
fprintf('* NOTE: This script runs a PROVISIONAL 60kW/15kWh/100km design point.  *\n');
fprintf('* It predates the altitude-derating fix (FIX 4) and does NOT reflect  *\n');
fprintf('* the current locked design (90kW/50km, Phase 4A-4C). Kept for EMS    *\n');
fprintf('* methodology history only - see header comment for details.         *\n');
fprintf('%s\n\n', repmat('*',1,78));

%% ================= VEHICLE / SYSTEM ASSUMPTIONS =================
fuel_mass_kg    = 120;      % initial fuel mass, kg
SFC             = 0.35;     % specific fuel consumption, kg/kWh (small turboshaft)
engine_rated_kW = 60;       % rated engine shaft power

battery_cap_kWh = 15;
SoC_min         = 0.20;     % protect battery health
SoC_max         = 1.00;
SoC_init        = 1.00;
elec_eff        = 0.90;     % battery -> motor chain efficiency

%% ================= DAY 1 POWER-REQUIRED NUMBERS (kW) =================
P_takeoff = 60 + 60;    % documented burst assumption
P_climb   = 89.29;      % includes rate-of-climb
P_cruise  = 51.89;
P_loiter  = 29.59;
P_landing = 26.20;

%% ================= MISSION GEOMETRY (NEW) =================
cruise_speed_kmh   = 250;                  % from baseline spec
operational_radius_km = 100;               % DESIGN CHOICE - tactical ISR radius, adjust as needed
t_cruise_leg = (operational_radius_km / cruise_speed_kmh) * 3600; % seconds, one-way

ROC       = 5;
h_cruise  = 5000;
t_climb   = h_cruise / ROC;
t_takeoff = 15;
t_landing = 5*60;

fprintf('Operational radius: %d km  ->  one-way cruise leg: %.0f s (%.1f min)\n', ...
    operational_radius_km, t_cruise_leg, t_cruise_leg/60);
fprintf('Derived climb duration: %.0f s (%.1f min)\n', t_climb, t_climb/60);

%% ================= FUEL RESERVES (safety-critical, held back before loiter) =================
% Reserve = fuel needed for cruise-BACK leg + landing, calculated BEFORE
% loiter is allowed to consume fuel toward depletion.
P_cruise_engine = min(P_cruise, engine_rated_kW);  % cruise is engine-only (demand < rated)
cruiseback_fuel_reserve_kg = (P_cruise_engine * (t_cruise_leg/3600)) * SFC;

P_landing_engine = min(P_landing, engine_rated_kW);
landing_fuel_reserve_kg = (P_landing_engine * (t_landing/3600)) * SFC;

total_reserve_kg = cruiseback_fuel_reserve_kg + landing_fuel_reserve_kg;
fprintf('Fuel reserved for cruise-back: %.2f kg | landing: %.2f kg | total reserve: %.2f kg\n', ...
    cruiseback_fuel_reserve_kg, landing_fuel_reserve_kg, total_reserve_kg);

%% ================= MISSION PHASE DEFINITIONS =================
split.takeoff     = struct('name','Takeoff',    'P',P_takeoff,'dur',t_takeoff,   'mode','fixed');
split.climb       = struct('name','Climb',      'P',P_climb,  'dur',t_climb,     'mode','fixed');
split.cruise_out  = struct('name','Cruise-Out', 'P',P_cruise, 'dur',t_cruise_leg,'mode','fixed');
split.loiter      = struct('name','Loiter',     'P',P_loiter, 'dur',NaN,         'mode','until_depletion');
split.cruise_back = struct('name','Cruise-Back','P',P_cruise, 'dur',t_cruise_leg,'mode','fixed');
split.landing     = struct('name','Landing',    'P',P_landing,'dur',t_landing,   'mode','fixed');

phase_order = {'takeoff','climb','cruise_out','loiter','cruise_back','landing'};

%% ================= SIMULATION =================
dt = 1;
fuel_kg = fuel_mass_kg;
SoC = SoC_init;
battery_kWh_remaining = SoC * battery_cap_kWh;

time_log = 0; fuel_log = fuel_kg; SoC_log = SoC; phase_log = {'Start'};
t_total = 0;
phase_durations = struct();
phase_fuel_used = struct();

for p = 1:length(phase_order)
    pname = phase_order{p};
    ph = split.(pname);
    P_demand = ph.P;

    if P_demand <= engine_rated_kW
        P_engine = P_demand;
        P_battery = 0;
        P_surplus_to_charge = (engine_rated_kW - P_demand) * 0.5;
    else
        P_engine = engine_rated_kW;
        P_battery = P_demand - engine_rated_kW;
        P_surplus_to_charge = 0;
    end

    phase_start_time = t_total;
    phase_start_fuel = fuel_kg;

    % Loiter must stop with enough fuel left for cruise-back + landing.
    % All other "until_depletion" logic removed - only loiter uses it now.
    if strcmp(pname, 'loiter')
        stop_threshold = total_reserve_kg;
    else
        stop_threshold = -inf; % not used for fixed phases
    end

    if strcmp(ph.mode, 'fixed')
        n_steps = round(ph.dur / dt);
        for k = 1:n_steps
            fuel_burn = (P_engine * dt/3600) * SFC;
            fuel_kg = fuel_kg - fuel_burn;

            batt_change = -(P_battery*dt/3600)/elec_eff + (P_surplus_to_charge*dt/3600)*elec_eff;
            battery_kWh_remaining = min(max(battery_kWh_remaining+batt_change, SoC_min*battery_cap_kWh), SoC_max*battery_cap_kWh);
            SoC = battery_kWh_remaining / battery_cap_kWh;

            t_total = t_total + dt;
            time_log(end+1)=t_total; fuel_log(end+1)=fuel_kg; SoC_log(end+1)=SoC; phase_log{end+1}=ph.name;
        end

    elseif strcmp(ph.mode, 'until_depletion')
        while fuel_kg > stop_threshold && SoC > SoC_min + 0.001
            fuel_burn = (P_engine * dt/3600) * SFC;
            fuel_kg = fuel_kg - fuel_burn;

            batt_change = -(P_battery*dt/3600)/elec_eff + (P_surplus_to_charge*dt/3600)*elec_eff;
            battery_kWh_remaining = min(max(battery_kWh_remaining+batt_change, SoC_min*battery_cap_kWh), SoC_max*battery_cap_kWh);
            SoC = battery_kWh_remaining / battery_cap_kWh;

            t_total = t_total + dt;
            time_log(end+1)=t_total; fuel_log(end+1)=fuel_kg; SoC_log(end+1)=SoC; phase_log{end+1}=ph.name;
        end
    end

    phase_durations.(pname) = t_total - phase_start_time;
    phase_fuel_used.(pname) = phase_start_fuel - fuel_kg;
    fprintf('%-12s duration: %8.1f s (%6.2f min) | fuel used: %6.2f kg | end SoC: %5.1f%%\n', ...
        ph.name, phase_durations.(pname), phase_durations.(pname)/60, phase_fuel_used.(pname), SoC*100);
end

%% ================= RESULTS & BENCHMARK COMPARISON =================
total_endurance_hr = t_total/3600;
loiter_hr = phase_durations.loiter/3600;

fprintf('\n=== TOTAL MISSION DURATION: %.2f hours ===\n', total_endurance_hr);
fprintf('=== TIME ON STATION (Loiter): %.2f hours (%.0f%% of mission) ===\n', ...
    loiter_hr, 100*phase_durations.loiter/t_total);
fprintf('Fuel remaining: %.2f kg | Final battery SoC: %.1f%%\n', fuel_kg, SoC*100);

% --- Benchmark vs real Indian MALE UAV programs ---
rustom1_hr = 10;   % DRDO Rustom-1, 800 kg, single conventional engine, no hybrid
fprintf('\n--- Benchmark: DRDO Rustom-1 (800 kg, conventional single-engine): %.0f h ---\n', rustom1_hr);
if total_endurance_hr >= rustom1_hr
    fprintf('RESULT: Design MEETS/EXCEEDS Rustom-1 class benchmark (%.1f%% of benchmark)\n', ...
        100*total_endurance_hr/rustom1_hr);
else
    fprintf('RESULT: Design is at %.1f%% of Rustom-1 class benchmark - gap of %.2f h remains\n', ...
        100*total_endurance_hr/rustom1_hr, rustom1_hr-total_endurance_hr);
end

fprintf('\n%s\n', repmat('-',1,78));
fprintf('REMINDER: the result above is for the PROVISIONAL 60kW/15kWh/100km\n');
fprintf('design point (methodology demonstration only). For the current,\n');
fprintf('validated design (90kW/50km, altitude-derated, optimized battery),\n');
fprintf('see Phase4A_Propulsion_Sizing.m / Phase4B_Integrated_PowerCore_Optimization.m.\n');
fprintf('%s\n', repmat('-',1,78));

%% ================= PLOTS =================
figure('Name','Day 2 v2 [SUPERSEDED - see Phase 4A/4B for current design]: ISR Mission Simulation');

subplot(3,1,1);
plot(time_log/60, fuel_log, 'b-', 'LineWidth', 1.5); grid on;
xlabel('Time (min)'); ylabel('Fuel (kg)'); title('Fuel Consumption Over Mission');

subplot(3,1,2);
plot(time_log/60, SoC_log*100, 'r-', 'LineWidth', 1.5); grid on;
xlabel('Time (min)'); ylabel('Battery SoC (%)'); title('Battery State of Charge Over Mission');
yline(SoC_min*100, '--k', 'Min SoC limit');

subplot(3,1,3);
phase_names = {'Takeoff','Climb','Cruise-Out','Loiter','Cruise-Back','Landing'};
phase_mins = [phase_durations.takeoff, phase_durations.climb, phase_durations.cruise_out, ...
              phase_durations.loiter, phase_durations.cruise_back, phase_durations.landing]/60;
bar(phase_mins); grid on;
set(gca, 'XTickLabel', phase_names);
ylabel('Duration (min)'); title('Mission Phase Breakdown (Loiter = mission value)');
