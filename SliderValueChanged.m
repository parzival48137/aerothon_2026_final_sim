classdef MySliderApp < matlab.apps.AppBase

    % -----------------------------------------------------------
    % PROPERTIES (The components of the app)
    % -----------------------------------------------------------
    properties (Access = public)
        UIFigure  matlab.ui.Figure
        UIAxes    matlab.ui.control.UIAxes
        Slider    matlab.ui.control.Slider
        Label     matlab.ui.control.Label
    end

    % -----------------------------------------------------------
    % CALLBACKS (The logic when you interact with the app)
    % -----------------------------------------------------------
    methods (Access = private)

        % Value changed function: Slider
        function SliderValueChanged(app, ~)
            try
                % 1. Get the slider value safely
                val = app.Slider.Value;
                
                % 2. Update the text label to show the current value
                app.Label.Text = ['Frequency: ', num2str(val, '%.1f'), ' Hz'];
                
                % 3. Update the plot based on the slider value
                x = linspace(0, 10, 1000);
                y = sin(val * x);
                plot(app.UIAxes, x, y, 'LineWidth', 2);
                
            catch ME
                % This prevents the "AbstractModel" crash and tells you the REAL error
                disp('--- ERROR CAUGHT IN SLIDER ---');
                disp(ME.message);
            end
        end
    end

    % -----------------------------------------------------------
    % COMPONENT INITIALIZATION (Building the UI)
    % -----------------------------------------------------------
    methods (Access = private)
        function createComponents(app)
            % Create UIFigure
            app.UIFigure = uifigure('Name', 'Working Slider App', 'Position', [100 100 400 300]);
            
            % Create UIAxes
            app.UIAxes = uiaxes(app.UIFigure, 'Position', [20 70 360 210]);
            
            % Create Slider
            app.Slider = uislider(app.UIFigure, 'ValueChangedFcn', createCallbackFcn(app, @SliderValueChanged, true));
            app.Slider.Position = [40 40 320 3];
            app.Slider.Limits = [1 10]; % Slider goes from 1 to 10
            app.Slider.Value = 1;       % Starting value
            
            % Create Label
            app.Label = uilabel(app.UIFigure, 'Position', [40 10 150 22], 'Text', 'Frequency: 1.0 Hz');
        end
    end

    % -----------------------------------------------------------
    % APP CREATION AND DELETION
    % -----------------------------------------------------------
    methods (Access = public)
        % Construct app
        function app = MySliderApp
            % Create UIFigure and components
            createComponents(app)
            
            % Execute the callback once to draw the initial plot on startup
            SliderValueChanged(app, []);
        end

        % Code that executes before app deletion
        function delete(app)
            delete(app.UIFigure)
        end
    end
end