// SPDX-License-Identifier: AGPL-3.0-only

using System.Globalization;
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using CouchSubs.App.Controls;
using CouchSubs.App.Theme;
using CouchSubs.App.Views;
using CouchSubs.Core;
using CouchSubs.Core.LgTv;
using CouchSubs.RemotePlay;
using CouchSubs.Shell;

namespace CouchSubs.App.Services;

/// <summary>
/// README ve sürüm sayfası görüntüleri (<c>COUCHSUBS_RENDER_SET=vitrin</c>, dil <c>COUCHSUBS_RENDER_LANG</c>) ve yerleşim
/// denetimi (<c>yerlesim</c>). Uygulamanın kendi ekranları, örnek verilerle: konsol ve TV bağlı, çeviri sürüyor, oyun
/// tanınmış, Canlı Akış dolu. Görüntülerde gerçek oyun karesi, kişisel veri, hata ve reklam bandı yoktur; sahne uygulamanın
/// kendi çizimi, oyun adı uydurma, cümleler deneme modunun özgün satırları (dört platformda aynı veri: Android
/// VitrinScreenshots.kt, Mac StoreScreenshotTests).
/// </summary>
public static partial class ScreenRenderer
{
    /// <summary>Vitrin takımının görüntü sayısı (bir dil); windows.yml en az bu sayıyı bekler.</summary>
    public const int ShowcaseCount = 8;

    /// <summary>Tanınmış oyun: gerçek oyun adı görüntülerde en az geçsin diye uydurma ad.</summary>
    private const string ShowcaseGame = "North Harbor";

    /// <summary>Örnek konuşma (deneme modunun satırları, iki uydurma konuşanla); en yenisi sonda.</summary>
    private static readonly (string Source, string Translation)[] ShowcaseLines = [.. new[] { 9, 4, 6, 0, 1, 2 }.Select((line, index) =>
    {
        var speaker = index % 2 == 0 ? "Elias" : "Mara";
        return ($"{speaker}: {DemoScript.Lines[line].English}", $"{speaker}: {DemoScript.Lines[line].Turkish}");
    })];

    /// <summary>Paketler sayfasının örnek listesi (paketler depoda yok).</summary>
    private static readonly IReadOnlyList<GamePackLibrary.Info> ShowcasePacks =
    [
        new("gta-6", "Grand Theft Auto VI", 683_718, true), new("red-dead-redemption-2", "Red Dead Redemption 2", 195_421, true),
        new("mafia-the-old-country", "Mafia: The Old Country", 18_064, true),
    ];

    private static void RunShowcase(Application app, string folder)
    {
        ThemeManager.Apply(app.Resources, true);
        UseShowcaseTexts();
        // Çeviri sürerken bant zaten kapalı; hazır (durmuş) ana ekranda da görünmesin.
        AdCatalog.Banners = [];
        var language = Localizer.Current.Language;
        string File(string name) => Path.Combine(folder, $"{name}-{language}.png");
        // Ana ekranın sayaçları (kare hızı, satır sayısı) birkaç saniyede oturur.
        Save(() => Home(Showcase()), Width, Height, File("01-ana"), settleMs: 2600);
        Save(() => Overlay(Showcase()), 1280, 720, File("02-altyazi-penceresi"));
        Save(() => Detach(Shell(Showcase(packs: ShowcasePacks), ShellTab.Settings, SettingsDestination.Packs)), Width, Height, File("03-oyun-paketleri"));
        Save(() => Detach(Shell(Showcase(), ShellTab.Settings, SettingsDestination.Translation)), Width, Height, File("04-ayarlar"));
        Save(() => Detach(Shell(Showcase(), ShellTab.Settings, SettingsDestination.Subtitles)), Width, Height, File("05-ayarlar-altyazi"));
        Save(() => new OnboardingView(ShowcaseSetup(OnboardingStep.Console)), Width, Height, File("06-kurulum-konsol"));
        Views.Steps.TvStep.PreviewState = new(ShowcaseTvs);
        Save(() => new OnboardingView(ShowcaseSetup(OnboardingStep.Tv)), Width, Height, File("07-kurulum-tv"));
        Views.Steps.TvStep.PreviewState = null;
        Save(() => Home(Showcase(running: false)), Width, Height, File("08-ana-hazir"));
    }

    /// <summary>
    /// Yerleşim denetimi (elle başlatılan windows.yml; COUCHSUBS_RENDER_SET=yerlesim): ana ekran (sakin ve bütün kartlar
    /// açıkken), kurulumun konsol ve çeviri adımları ve Ayarlar, dört pencere boyunda. "tam-" öneklilerde Ayarlar sayfası baştan
    /// sona tek görüntüde.
    /// </summary>
    private static void RunLayout(Application app, string folder)
    {
        var sizes = new (int Width, int Height, string Name)[]
        {
            (Width, Height, "1200x760"), (1180, 700, "1180x700"), (1093, 582, "1366x768-125"), (1280, 688, "1920x1080-150"),
        };
        UseShowcaseTexts();
        var pages = SettingsPages.Take(6).ToArray();
        foreach (var dark in new[] { true, false })
        {
            ThemeManager.Apply(app.Resources, dark);
            var suffix = dark ? "koyu" : "acik";
            foreach (var (width, height, name) in sizes)
            {
                string File(string screen) => Path.Combine(folder, $"{name}-{screen}-{suffix}.png");
                Save(() => Home(Showcase()), width, height, File("ana"), settleMs: 1200);
                Save(() => Home(Troubled()), width, height, File("ana-dikkat"), settleMs: 1200);
                Save(() => new OnboardingView(ShowcaseSetup(OnboardingStep.Console)), width, height, File("kurulum-konsol"));
                Save(() => new OnboardingView(ShowcaseSetup(OnboardingStep.BetterTranslation)), width, height, File("kurulum-ceviri"));
                foreach (var (page, title) in dark ? pages : pages.Take(1))
                    Save(() => Detach(Shell(Showcase(), ShellTab.Settings, page)), width, height, File($"ayarlar-{title}"));
            }
        }
        ThemeManager.Apply(app.Resources, true);
        foreach (var (page, title) in pages)
            Save(() => Detach(Shell(Showcase(running: false, free: true), ShellTab.Settings, page)), Width, 3400, Path.Combine(folder, $"tam-ayarlar-{title}.png"));
        Save(() => Home(Troubled()), Width, 1500, Path.Combine(folder, "tam-ana-dikkat.png"), settleMs: 1200);
        foreach (var step in new[] { OnboardingStep.Console, OnboardingStep.BetterTranslation })
            Save(() => new OnboardingView(ShowcaseSetup(step)), Width, 1300, Path.Combine(folder, $"tam-kurulum-{step}.png"));
    }

    /// <summary>Sayı biçimi arayüz diliyle aynı (4.120), sürüm "dev" değil, Görünüm önizlemesinde özgün cümleler.</summary>
    private static void UseShowcaseTexts()
    {
        var turkish = Localizer.Current.Language == "tr";
        CultureInfo.CurrentCulture = CultureInfo.DefaultThreadCurrentCulture = new CultureInfo(turkish ? "tr-TR" : "en-US");
        SettingsView.PreviewVersion = AppVersion.Development;
        AppearanceEditor.PreviewSample = [("Elias", DemoScript.Lines[5].Turkish.Split(" Burada")[0]), ("Mara", DemoScript.Lines[2].Turkish), ("Elias", DemoScript.Lines[6].Turkish)];
    }

    /// <summary>Ana ekran penceresi: bu oturum bir dakikadan uzun süredir açık, örnek kareler saniyede on kez sayılır.</summary>
    private static FrameworkElement Home(AppController controller)
    {
        MainView.PreviewStartedAt = DateTime.UtcNow.AddMinutes(-2);
        var view = Detach(Shell(controller, ShellTab.Home));
        MainView.PreviewStartedAt = null;
        if (!controller.IsRunning) return view;
        var frames = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(98) };
        frames.Tick += (_, _) => Raise(controller, nameof(AppController.LastFrame));
        view.Loaded += (_, _) => frames.Start();
        view.Unloaded += (_, _) => frames.Stop();
        return view;
    }

    /// <summary>Bilgisayar ekranındaki altyazı penceresi; arkasında uygulamanın kendi çizdiği sahne (önizlemedekinin aynısı).</summary>
    private static FrameworkElement Overlay(AppController controller)
    {
        var scene = new Grid();
        scene.Children.Add(new Border { Background = PerdeBrushes.Scene() });
        scene.Children.Add(new ProjectorLight());
        scene.Children.Add(SubtitleOverlayWindow.ForRender(controller, ShowcaseLines[^1].Translation, 1280, 720));
        return scene;
    }

    private static IReadOnlyList<LgTv> ShowcaseTvs => Localizer.Current.Language == "tr"
        ? [new("Salon TV", "192.168.1.50"), new("Yatak Odası TV", "192.168.1.51")]
        : [new("Living Room TV", "192.168.1.50"), new("Bedroom TV", "192.168.1.51")];

    /// <summary>Kurulumu bitmiş uygulama: konsol ve TV bağlı, oyun tanınmış, uygulama güncel; istenirse çeviri sürüyor.</summary>
    private static AppController Showcase(bool running = true, bool free = false, IReadOnlyList<GamePackLibrary.Info>? packs = null)
    {
        var values = new Dictionary<string, object>
        {
            [StoreKeys.AccountId] = new byte[8],
            [StoreKeys.Console] = new RegisteredConsole("192.168.1.103", "PS5-002", new byte[16], new byte[16]),
            [StoreKeys.Tv] = ShowcaseTvs[0],
            [StoreKeys.TvKey] = "key",
        };
        if (!free) values[StoreKeys.GeminiKey] = "sample";
        var settings = new UserSettings { SettingsLayoutNoticeSeen = true, UsageNoticeSeen = true };
        var controller = new AppController(new ShowcaseServices(), new ShowcaseStore(values),
            new ShowcaseSettings(free ? settings : settings.WithEngine(TranslationEngine.Gemini)), new DemoSleep(), Localizer.Current, action => action());
        // Uydurma oyunun paketi yalnız ana ekranda ("Paket Var"); Paketler sayfası gerçek paket adlarını gösterir.
        Set(controller, nameof(AppController.InstalledPacks), packs ?? [new("north-harbor", ShowcaseGame, 212, true)]);
        controller.ChooseGame(ShowcaseGame);
        if (running) Start(controller);
        return controller;
    }

    private static void Start(AppController controller)
    {
        var history = (SubtitleHistory)Field("history").GetValue(controller)!;
        var now = DateTime.UtcNow;
        for (var index = 0; index < ShowcaseLines.Length; index++)
        {
            var age = ShowcaseLines.Length - 1 - index;
            history.Add(ShowcaseLines[index].Source, ShowcaseLines[index].Translation, index == 2 ? LineOrigin.Engine : LineOrigin.Pack,
                now.AddSeconds(-9 * age - 2));
        }
        var delays = (Queue<int>)Field("recentDelays").GetValue(controller)!;
        foreach (var delay in new[] { 138, 151, 149, 146 }) delays.Enqueue(delay);
        Set(controller, nameof(AppController.IsRunning), true);
        Set(controller, nameof(AppController.SessionState), SessionState.Streaming);
        Set(controller, nameof(AppController.TvClients), 1);
        Set(controller, nameof(AppController.LastTranslation), ShowcaseLines[^1].Translation);
    }

    /// <summary>Kartların hepsi açık: TV uygulaması bağlı değil, bağlantı koptu ("Yeniden bağlan"), ana hesap ipucu.</summary>
    private static AppController Troubled()
    {
        var controller = Showcase();
        Set(controller, nameof(AppController.TvClients), 0);
        Set(controller, nameof(AppController.SessionState), SessionState.Connecting);
        Set(controller, nameof(AppController.OffersReconnect), true);
        return controller;
    }

    private static AppController ShowcaseSetup(OnboardingStep step)
    {
        var values = new Dictionary<string, object> { [StoreKeys.AccountId] = new byte[8] };
        return new AppController(new ShowcaseServices(), new ShowcaseStore(values), new ShowcaseSettings(new UserSettings()), new DemoSleep(),
            Localizer.Current, action => action()) { Step = step };
    }

    private static FieldInfo Field(string name) => typeof(AppController).GetField(name, BindingFlags.NonPublic | BindingFlags.Instance)!;

    private static void Set(AppController controller, string property, object value) =>
        typeof(AppController).GetProperty(property)!.GetSetMethod(nonPublic: true)!.Invoke(controller, [value]);

    private static void Raise(AppController controller, string property) =>
        typeof(AppController).GetMethod("Changed", BindingFlags.NonPublic | BindingFlags.Instance)!.Invoke(controller, [new[] { property }]);

    private sealed class ShowcaseStore(Dictionary<string, object> values) : IAppStore
    {
        public void Save<T>(string key, T value) { if (value is not null) values[key] = value; }
        public T? Load<T>(string key) => values.TryGetValue(key, out var value) && value is T found ? found : default;
        public void Remove(string key) => values.Remove(key);
    }

    private sealed class ShowcaseSettings(UserSettings settings) : ISettingsStore
    {
        public UserSettings Load() => settings;
        public void Save(UserSettings value) { }
    }

    private sealed class ShowcaseServices : DemoServices
    {
        public override IUpdater? Updater { get; } = new CurrentVersion();
        public override Task<IReadOnlyList<ConsoleInfo>> DiscoverConsolesAsync() =>
            Task.FromResult<IReadOnlyList<ConsoleInfo>>([new("192.168.1.103", "PS5-002", true)]);
        public override Task<IReadOnlyList<LgTv>> DiscoverTvsAsync() => Task.FromResult(ShowcaseTvs);
    }

    /// <summary>Güncelleme denetimi "bu sürüm güncel" sonucunu verir.</summary>
    private sealed class CurrentVersion : IUpdater
    {
        public bool CanUpdateItself => true;
        public Uri DownloadPage => new("https://couchsubs.com");
        public Task<string?> CheckAsync() => Task.FromResult<string?>(null);
        public Task<IReadOnlyList<ReleaseNoteRun>> ReleaseNotesAsync(string version) => Task.FromResult<IReadOnlyList<ReleaseNoteRun>>([]);
        public Task InstallAsync(IProgress<double> progress, Action? beforeRestart = null) => Task.CompletedTask;
    }
}
