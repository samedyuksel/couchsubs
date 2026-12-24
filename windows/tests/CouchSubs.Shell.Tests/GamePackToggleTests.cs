// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using CouchSubs.Shell;

namespace CouchSubs.Shell.Tests;

/// <summary>Ayarlar › Çeviri › Oyun paketleri: paketler tek tek kapatılıp açılır, içe aktarılan paket silinir (iPhone ile aynı).</summary>
public sealed class GamePackToggleTests : IDisposable
{
    private const string Line = "Hold the gate";
    private readonly DirectoryInfo directory = Directory.CreateTempSubdirectory("couchsubs-paket-");
    private readonly MemoryStore store = new();

    public void Dispose() => directory.Delete(recursive: true);

    private string Write(string id, string title, string line, string translation)
    {
        var file = Path.Combine(directory.FullName, id + ".json");
        File.WriteAllText(file, JsonSerializer.Serialize(new { format = 1, id, title, entries = new Dictionary<string, string> { [PackKey.Key(line)!] = translation } }));
        return file;
    }

    private async Task<(AppController Controller, FakeServices Services)> Open()
    {
        var services = new FakeServices { GamePacks = new GamePackLibrary(null, directory.FullName), ReaderLines = Reading.FromText(Line) };
        var controller = AppControllerTests.Make(services, store);
        controller.Settings = controller.Settings with { FrameSource = FrameSource.RemotePlayWindow, Output = SubtitleOutput.Computer, GamePacks = true };
        await controller.ReloadGamePacks();
        return (controller, services);
    }

    /// <summary>Ayarlardaki raf: silme ve açıp kapatma buradaki kartlardan yapılır.</summary>
    private static IReadOnlyList<PackShelfItem> Shelf(AppController controller) => GameCatalog.PackShelf(controller.InstalledPacks);

    private static async Task<LineOrigin> OriginOfTheNextLine(AppController controller, FakeServices services)
    {
        await controller.StartAsync();
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (controller.History.Count == 0 && DateTime.UtcNow < deadline)
        {
            services.Streams[^1].Emit(Frame.Blank(64, 64));
            await Task.Delay(30);
        }
        var origin = Assert.Single(controller.History).Origin;
        controller.Stop();
        return origin;
    }

    [Fact]
    public async Task DisabledPackIsNotUsedAndStaysOffAfterRestart()
    {
        Write("community-test-game", "Test Game", Line, "Kapıyı tutun.");
        var (controller, services) = await Open();
        var pack = Assert.Single(Shelf(controller));
        Assert.True(controller.PackEnabled(pack));
        controller.SetPack(pack, on: false);
        Assert.False(controller.PackEnabled(pack));
        Assert.Equal(LineOrigin.Engine, await OriginOfTheNextLine(controller, services));
        controller.Dispose();

        var (reopened, _) = await Open();
        pack = Assert.Single(Shelf(reopened));
        Assert.False(reopened.PackEnabled(pack));
        reopened.SetPack(pack, on: true);
        reopened.Dispose();

        var (enabled, again) = await Open();
        Assert.True(enabled.PackEnabled(Assert.Single(Shelf(enabled))));
        Assert.Equal(LineOrigin.Pack, await OriginOfTheNextLine(enabled, again));
        enabled.Dispose();
    }

    [Fact]
    public async Task DisablingOnePackLeavesTheOthersOn()
    {
        Write("community-test-game", "Test Game", Line, "Kapıyı tutun.");
        Write("community-other-game", "Other Game", "Open the northern gate.", "Kuzey kapısını aç.");
        var (controller, services) = await Open();
        controller.SetPack(Shelf(controller).Single(p => p.Title == "Other Game"), on: false);
        Assert.True(controller.PackEnabled(Shelf(controller).Single(p => p.Title == "Test Game")));
        Assert.Equal(LineOrigin.Pack, await OriginOfTheNextLine(controller, services));
        controller.Dispose();
    }

    [Fact]
    public async Task ChoiceStaysForTheSessionWhenItCannotBeSaved()
    {
        Write("community-test-game", "Test Game", Line, "Kapıyı tutun.");
        var (controller, _) = await Open();
        store.RejectWrites = true;
        var pack = Assert.Single(Shelf(controller));
        controller.SetPack(pack, on: false);
        Assert.False(controller.PackEnabled(pack));
        controller.Dispose();
    }

    [Fact]
    public async Task ImportedPackIsDeletedAndComesBackEnabledWhenImportedAgain()
    {
        var file = Write("community-test-game", "Test Game", Line, "Kapıyı tutun.");
        Write("shipped-game", "Shipped Game", "Open the northern gate.", "Kuzey kapısını aç.");
        var (controller, _) = await Open();
        var shipped = Shelf(controller).Single(p => p.Title == "Shipped Game");
        Assert.False(controller.CanDeletePack(shipped));
        await controller.DeletePackAsync(shipped);
        Assert.Equal(2, Shelf(controller).Count);

        var imported = Shelf(controller).Single(p => p.Title == "Test Game");
        Assert.True(controller.CanDeletePack(imported));
        controller.SetPack(imported, on: false);
        await controller.DeletePackAsync(imported);
        Assert.False(File.Exists(file));
        Assert.Equal("Shipped Game", Assert.Single(Shelf(controller)).Title);

        Write("community-test-game", "Test Game", Line, "Kapıyı tutun.");
        await controller.ReloadGamePacks();
        Assert.True(controller.PackEnabled(Shelf(controller).Single(p => p.Title == "Test Game")));
        controller.Dispose();
    }
}
