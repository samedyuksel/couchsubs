// SPDX-License-Identifier: AGPL-3.0-only

using System.Windows;
using CouchSubs.App.Controls;
using CouchSubs.App.Theme;
using System.Windows.Controls;
using CouchSubs.Core;
using CouchSubs.Shell;

namespace CouchSubs.App.Views.Steps;

/// <summary>
/// Kurulumun son adımı, Bağlantı Testi (Mac TryItStep): görüntü kaynağı, çeviri ve deneme altyazısı sırayla gerçekten
/// denenir (<see cref="AppController.RunConnectionTestAsync"/>). Tikler eskiden kayda bakıyor, denenmeden yeşil görünüyordu.
/// </summary>
public partial class TestStep : UserControl
{
    /// <summary>Abone olunan denetleyici: sayfadan çıkınca DataContext boşalsa da aboneliği bununla kaldırırız.</summary>
    private AppController? subscribed;
    /// <summary>"Görmüyorum" (altyazı bu bilgisayardayken): pencerenin nerede aranacağı yazılır, yer ayarı açılır.</summary>
    private bool notSeen;

    public TestStep()
    {
        InitializeComponent();
        // Perde önizlemesi: örnek Türkçe altyazı plakası (Mac DSPerdePreview).
        Preview.SetLine("Lucia:", "Hazır olduğunda haber ver, gidiyoruz.", 15);
        Loaded += (_, _) =>
        {
            if (DataContext is not AppController controller) return;
            if (subscribed is not null) subscribed.PropertyChanged -= OnChanged;
            subscribed = controller;
            controller.ResetConnectionTest();
            controller.PropertyChanged += OnChanged;
            ShowTarget();
            ShowTest();
        };
        Unloaded += (_, _) =>
        {
            if (subscribed is not null) subscribed.PropertyChanged -= OnChanged;
            subscribed = null;
        };
    }

    private AppController Controller => (AppController)DataContext;

    /// <summary>Altyazı TV'ye gidiyor mu; gitmiyorsa bu bilgisayarda aranır.</summary>
    private bool OnTv => Controller.ShowsOnTv;

    private void OnChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(AppController.ConnectionTest) or nameof(AppController.TestingConnection) or nameof(AppController.Tv)
            or nameof(AppController.Console))
            Dispatcher.BeginInvoke(ShowTest);
    }

    /// <summary>Altyazı TV'de mi bu ekranda mı aranacak: adımın metni, soru ve yer ayarı düğmesi.</summary>
    private void ShowTarget()
    {
        var text = Localizer.Current;
        Layout.Message = text[OnTv ? "We test each part one by one. You should see a sample Turkish subtitle on the TV."
            : "We test each part one by one. You should see a sample Turkish subtitle on this screen."];
        Question.Title = text[OnTv ? "Do you see this subtitle on the TV?" : "Do you see this subtitle on the screen?"];
        Adjust.Visibility = Controller.Settings.Output == SubtitleOutput.Computer ? Visibility.Visible : Visibility.Collapsed;
        AutoOpenNote.Visibility = OnTv ? Visibility.Visible : Visibility.Collapsed;
    }

    /// <summary>Çizelge ve düğmeler testin sonucuna göre: yalnız başarılı deneme tik alır, olmayan satırda nedeni yazar.</summary>
    private void ShowTest()
    {
        // Sayfadan çıkıldıktan sonra kuyruktan gelen çağrı: DataContext boş olabilir (#1189).
        if (DataContext is not AppController controller) return;
        var text = Localizer.Current;
        var test = controller.ConnectionTest;
        var marks = test.Marks;
        var (sourceTitle, source) = controller.TestedSource;
        var engine = controller.Settings.UsesPackOnlySubtitles() ? text["Game Packs"]
            : controller.OnlineTranslationActive ? controller.Settings.OnlineEngine.DisplayName() : text["Free Translation"];
        var screen = OnTv ? controller.Tv?.Name ?? "TV" : text["This PC"];
        Timeline.Steps =
        [
            new(text[sourceTitle], Detail(source, test.Picture), Phase(marks[0])),
            new(text["Translation Working"], Detail(engine, test.Translation), Phase(marks[1])),
            new(text[OnTv ? "TV Shows the Subtitle" : "Subtitle on This Screen"], Detail(screen, test.Subtitle), Phase(marks[2])),
        ];

        var tried = test.Subtitle.Tried;
        Run.Content = text[controller.TestingConnection ? "Testing…" : tried ? "Try Again" : "Start the Test"];
        Run.Style = (Style)FindResource(tried ? "SecondaryButton" : "PrimaryButton");
        Run.IsEnabled = !controller.TestingConnection;
        PerdeProps.SetBusy(Run, controller.TestingConnection);
        Yes.IsEnabled = tried;
        No.IsEnabled = tried;
        Hint.Visibility = tried ? Visibility.Visible : Visibility.Collapsed;
        Hint.Text = text[OnTv ? "If you don't see it, make sure the CouchSubs TV app is open and connect the TV again."
            : notSeen ? "The subtitle window may be on another display or behind a window. It's in position mode now: drag it to where you want."
            : "If you don't see it, send it again. It shows for a few seconds at the bottom of the screen."];

        // Satırın altı: ad ve denemenin durumu; olmadıysa nedeni.
        string Detail(string name, TestOutcome outcome) => outcome.Phase switch
        {
            TestPhase.Waiting => $"{name} · {text["Not tested yet"]}",
            TestPhase.Running => $"{name} · {text["Testing…"]}",
            TestPhase.Failed => outcome.Reason ?? name,
            _ => name,
        };
        static StepPhase Phase(TestMark mark) => mark switch
        {
            TestMark.Done => StepPhase.Done,
            TestMark.Current => StepPhase.Current,
            _ => StepPhase.Todo,
        };
    }

    private async void OnRun(object sender, RoutedEventArgs e)
    {
        notSeen = false;
        try { await Controller.RunConnectionTestAsync(); }
        catch (Exception error) { StartupGuard.Log("Bağlantı testi yapılamadı", error); }
    }

    private void OnAdjust(object sender, RoutedEventArgs e) => Controller.OverlayAdjusting = true;

    private void OnYes(object sender, RoutedEventArgs e)
    {
        // Konumlandırılırken "Evet" denirse yeni yer kaydedilir (Bitti gibi).
        Controller.CommitOverlayEdit();
        Controller.Advance();
    }

    /// <summary>TV kurulumu yalnız altyazı TV'ye gidiyorsa açılır; bilgisayarda altyazı penceresi öne gelir ve taşınır.</summary>
    private void OnNo(object sender, RoutedEventArgs e)
    {
        if (OnTv)
        {
            Controller.Step = OnboardingStep.Tv;
            return;
        }
        notSeen = true;
        ShowTest();
        Controller.OverlayAdjusting = true;
    }
}
