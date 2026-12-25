// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;
using CouchSubs.Core.LgTv;

namespace CouchSubs.Shell.Tests;

/// <summary>Ayarlar'daki "Uygulama Sürümü" ve "TV Uygulaması" satırları: yalnız bilinen durum yazılır.</summary>
public sealed class VersionRowsTests : IDisposable
{
    private readonly string folder = Path.Combine(Path.GetTempPath(), "couchsubs-version-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
    }

    private static AppController Controller(IUpdater? updater) => new(new FakeServices { Updater = updater }, new MemoryStore(),
        new MemorySettings(), new FakeSleep(), Localizer.ForLanguage("tr"), action => action());

    private FakeUpdater Updater(string? latest) => new("0.1.0-beta.134", Path.Combine(folder, "deneme.json")) { Latest = latest };

    [Fact]
    public async Task AppVersionStateFollowsTheUpdateCheck()
    {
        var current = Controller(Updater(null));
        Assert.Equal(VersionState.Unknown, current.AppVersionState);
        await current.CheckForUpdateAsync();
        Assert.Equal(VersionState.UpToDate, current.AppVersionState);

        var old = Controller(Updater("0.1.0-beta.135"));
        await old.CheckForUpdateAsync();
        Assert.Equal(VersionState.UpdateAvailable, old.AppVersionState);
    }

    /// Ağ yokken ve geliştirici derlemesinde "Güncel" yazılmaz.
    [Fact]
    public async Task AppVersionStateStaysUnknownWhenItCannotBeChecked()
    {
        var offline = Updater(null);
        offline.CheckError = new HttpRequestException("ağ yok");
        var controller = Controller(offline);
        await controller.CheckForUpdateAsync();
        Assert.Equal(VersionState.Unknown, controller.AppVersionState);

        var developer = Updater(null);
        developer.IsDevelopmentBuild = true;
        controller = Controller(developer);
        await controller.CheckForUpdateAsync();
        Assert.Equal(VersionState.Unknown, controller.AppVersionState);

        controller = Controller(null);
        await controller.CheckForUpdateAsync();
        Assert.Equal(VersionState.Unknown, controller.AppVersionState);
    }

    private static TvAppRow Row(string? version, TvAppOutdated? outdated = null, string? bundled = "0.9.150", bool missing = false,
                                bool canInstall = true, bool canReinstall = false) =>
        TvAppRow.Of(version, outdated, bundled, missing, canInstall, canReinstall);

    [Fact]
    public void TvAppRowShowsVersionStateAndAction()
    {
        Assert.Equal(new TvAppRow("0.9.150", VersionState.UpToDate, TvAppRowAction.None), Row("0.9.150"));
        Assert.Equal(new TvAppRow("0.9.150", VersionState.UpToDate, TvAppRowAction.Reinstall), Row("0.9.150", canReinstall: true));
        Assert.Equal(new TvAppRow("0.9.140", VersionState.UpdateAvailable, TvAppRowAction.Update), Row("0.9.140"));
        Assert.Equal(new TvAppRow("< 0.9.69", VersionState.UpdateAvailable, TvAppRowAction.Update),
            Row(null, new TvAppOutdated(TvAppOutdated.Unreported, "0.9.150")));
        Assert.Equal(new TvAppRow(null, VersionState.NotInstalled, TvAppRowAction.Install), Row(null, missing: true));
    }

    /// TV'de uygulama olup olmadığı bilinmiyorsa "Kurulu değil" denmez; paket yoksa sürüm karşılaştırılmaz.
    [Fact]
    public void TvAppRowDoesNotClaimWhatIsNotKnown()
    {
        Assert.Equal(new TvAppRow(null, VersionState.Unknown, TvAppRowAction.Install), Row(null));
        Assert.Equal(new TvAppRow(null, VersionState.Unknown, TvAppRowAction.None), Row(null, canInstall: false));
        Assert.Equal(new TvAppRow("0.9.150", VersionState.Unknown, TvAppRowAction.None), Row("0.9.150", bundled: null));
    }

    /// Google Play'den kurulan TV uygulaması TV'deki Play Store'dan güncellenir: düğme çıkmaz.
    [Fact]
    public void PlayCopyHasNoButton() =>
        Assert.Equal(new TvAppRow("0.9.140", VersionState.UpdateAvailable, TvAppRowAction.None),
            Row("0.9.140", new TvAppOutdated("0.9.140", "0.9.150", FromPlay: true)));
}
