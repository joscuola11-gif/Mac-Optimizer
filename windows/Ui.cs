using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;

namespace PCOptimizer
{
    /// <summary>Tema scuro e mattoncini dell'interfaccia, come nell'app Mac.</summary>
    public static class Ui
    {
        public static readonly Brush Background = Hex("#0F1117");
        public static readonly Brush Sidebar = Hex("#151823");
        public static readonly Brush CardFill = Hex("#1B1F2C");
        public static readonly Brush Line = Hex("#2A2F40");
        public static readonly Brush TextMain = Hex("#F2F4FA");
        public static readonly Brush TextDim = Hex("#939AB0");
        public static readonly Brush Accent = Hex("#6C7CFF");
        public static readonly Brush Accent2 = Hex("#A855F7");
        public static readonly Brush Good = Hex("#34D399");
        public static readonly Brush Warn = Hex("#FBBF24");
        public static readonly Brush Bad = Hex("#F87171");

        public static Brush Hex(string value)
        {
            var brush = (SolidColorBrush)new BrushConverter().ConvertFromString(value);
            brush.Freeze();
            return brush;
        }

        private const string Styles = @"
<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'
                    xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
  <LinearGradientBrush x:Key='Brand' StartPoint='0,0' EndPoint='1,1'>
    <GradientStop Color='#6C7CFF' Offset='0'/><GradientStop Color='#A855F7' Offset='1'/>
  </LinearGradientBrush>
  <Style TargetType='Button'>
    <Setter Property='Foreground' Value='#F2F4FA'/><Setter Property='FontWeight' Value='SemiBold'/>
    <Setter Property='Background' Value='{StaticResource Brand}'/><Setter Property='Padding' Value='16,8'/>
    <Setter Property='Margin' Value='0,0,8,0'/><Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'>
      <Border x:Name='b' Background='{TemplateBinding Background}' CornerRadius='8' Padding='{TemplateBinding Padding}'>
        <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Opacity' Value='0.85'/></Trigger>
        <Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.4'/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key='Switch' TargetType='CheckBox'>
    <Setter Property='Cursor' Value='Hand'/><Setter Property='VerticalAlignment' Value='Center'/>
    <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='CheckBox'>
      <Border x:Name='track' Width='40' Height='22' CornerRadius='11' Background='#2A2F40'>
        <Ellipse x:Name='dot' Width='18' Height='18' Fill='White' HorizontalAlignment='Left' Margin='2,0'/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property='IsChecked' Value='True'>
          <Setter TargetName='track' Property='Background' Value='#6C7CFF'/>
          <Setter TargetName='dot' Property='HorizontalAlignment' Value='Right'/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key='Nav' TargetType='RadioButton'>
    <Setter Property='Foreground' Value='#939AB0'/><Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Margin' Value='0,2'/>
    <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='RadioButton'>
      <Border x:Name='b' CornerRadius='8' Padding='12,9' Background='Transparent'>
        <ContentPresenter/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property='IsChecked' Value='True'>
          <Setter TargetName='b' Property='Background' Value='{StaticResource Brand}'/>
          <Setter Property='Foreground' Value='White'/><Setter Property='FontWeight' Value='SemiBold'/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType='TextBox'>
    <Setter Property='Foreground' Value='#F2F4FA'/><Setter Property='Background' Value='#0F1117'/>
    <Setter Property='BorderBrush' Value='#2A2F40'/><Setter Property='CaretBrush' Value='White'/>
    <Setter Property='Padding' Value='8,6'/><Setter Property='FontSize' Value='15'/>
  </Style>
</ResourceDictionary>";

        private static ResourceDictionary resources;

        public static ResourceDictionary Resources
        {
            get { return resources ?? (resources = (ResourceDictionary)XamlReader.Parse(Styles)); }
        }

        public static TextBlock Label(string text, double size = 13, Brush color = null, bool bold = false)
        {
            return new TextBlock
            {
                Text = text, FontSize = size, Foreground = color ?? TextMain, TextWrapping = TextWrapping.Wrap,
                FontWeight = bold ? FontWeights.Bold : FontWeights.Normal
            };
        }

        public static TextBlock Note(string text)
        {
            var label = Label(text, 12, TextDim);
            label.Margin = new Thickness(0, 4, 0, 4);
            return label;
        }

        public static Border Card(string title, params UIElement[] children)
        {
            var stack = new StackPanel();
            var head = Label(title, 14, TextMain, true);
            head.Margin = new Thickness(0, 0, 0, 8);
            stack.Children.Add(head);
            foreach (var child in children) if (child != null) stack.Children.Add(child);
            return new Border
            {
                Background = CardFill, BorderBrush = Line, BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(14), Padding = new Thickness(18),
                Margin = new Thickness(0, 0, 0, 16), Child = stack
            };
        }

        public static Button Button(string text, Action action, bool ghost = false)
        {
            var button = new Button { Content = text };
            if (ghost) button.Background = Line;
            button.Click += (s, e) => action();
            return button;
        }

        public static CheckBox Switch(bool on, Action<bool> changed)
        {
            var box = new CheckBox { IsChecked = on, Style = (Style)Resources["Switch"] };
            box.Click += (s, e) => changed(box.IsChecked == true);
            return box;
        }

        public static StackPanel Buttons(params UIElement[] children)
        {
            var panel = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 8, 0, 0) };
            foreach (var child in children) panel.Children.Add(child);
            return panel;
        }

        public static Grid Row(string title, string detail, UIElement trailing)
        {
            var grid = new Grid { Margin = new Thickness(0, 5, 0, 5) };
            grid.ColumnDefinitions.Add(new ColumnDefinition());
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var texts = new StackPanel { Margin = new Thickness(0, 0, 12, 0) };
            texts.Children.Add(Label(title));
            if (!string.IsNullOrEmpty(detail)) texts.Children.Add(Label(detail, 12, TextDim));
            grid.Children.Add(texts);
            if (trailing != null)
            {
                Grid.SetColumn(trailing, 1);
                grid.Children.Add(trailing);
            }
            return grid;
        }
    }

    /// <summary>Grafico a linea degli ultimi 60 campioni (valori 0...1).</summary>
    public sealed class Chart : FrameworkElement
    {
        private readonly List<double> values;
        private readonly Brush color;

        public Chart(List<double> values, Brush color)
        {
            this.values = values;
            this.color = color;
            Height = 70;
        }

        protected override void OnRender(DrawingContext dc)
        {
            dc.DrawRoundedRectangle(Ui.Background, null, new Rect(RenderSize), 8, 8);
            if (values.Count < 2) return;
            var pen = new Pen(color, 2);
            double step = ActualWidth / 59;
            int start = 60 - values.Count;
            for (int i = 1; i < values.Count; i++)
                dc.DrawLine(pen,
                    new Point((start + i - 1) * step, ActualHeight * (1 - values[i - 1])),
                    new Point((start + i) * step, ActualHeight * (1 - values[i])));
        }
    }

    /// <summary>Anello percentuale della dashboard.</summary>
    public sealed class Ring : FrameworkElement
    {
        private double value;

        public Ring() { Width = 100; Height = 100; }

        public void Set(double v)
        {
            value = Math.Max(0, Math.Min(1, v));
            InvalidateVisual();
        }

        protected override void OnRender(DrawingContext dc)
        {
            var center = new Point(50, 50);
            dc.DrawEllipse(null, new Pen(Ui.Line, 10), center, 44, 44);
            var color = value < 0.65 ? Ui.Good : (value < 0.85 ? Ui.Warn : Ui.Bad);
            var pen = new Pen(color, 10) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
            double angle = Math.Max(0.01, Math.Min(0.999, value)) * 2 * Math.PI;
            var figure = new PathFigure { StartPoint = new Point(50, 6) };
            figure.Segments.Add(new ArcSegment(
                new Point(50 + 44 * Math.Sin(angle), 50 - 44 * Math.Cos(angle)), new Size(44, 44), 0,
                angle > Math.PI, SweepDirection.Clockwise, true));
            dc.DrawGeometry(null, pen, new PathGeometry(new[] { figure }));
        }
    }
}
