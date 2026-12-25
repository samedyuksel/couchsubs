// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core.LgTv;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Android TV uygulamasının kaynağı ve güncelleme önerisi (#1809). Ortak deneme dosyası tv-app-source.json (Mac/iPhone
/// <c>TVAppSourceTests</c>, Android <c>TvAppSourceTest</c> aynı dosyayı okur).
/// </summary>
public class TvAppSourceTests
{
    private static JsonElement Fixture() =>
        JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("tv-app-source.json"))).RootElement;

    private static List<JsonElement> Items(JsonElement root, string name)
    {
        var items = root.GetProperty(name).EnumerateArray().ToList();
        Assert.NotEmpty(items);
        return items;
    }

    private static string? Text(JsonElement item, string name) => item.GetProperty(name).GetString();

    private static bool? Flag(JsonElement item, string name) =>
        item.GetProperty(name) is { ValueKind: not JsonValueKind.Null } value ? value.GetBoolean() : null;

    private static KnownTvApp Known(JsonElement item) => new(Flag(item, "knownPlay"), Text(item, "knownVersion"));

    private static TvAppSource Source(string? name) => name switch
    {
        "play" => TvAppSource.Play,
        "adb" => TvAppSource.Adb,
        "unknown" => TvAppSource.Unknown,
        _ => throw new InvalidDataException(name),
    };

    private static TvAppPlatform? Platform(string? name) => name switch
    {
        "android" => TvAppPlatform.Android,
        "tizen" => TvAppPlatform.Tizen,
        "webos" => TvAppPlatform.WebOs,
        null => null,
        _ => throw new InvalidDataException(name),
    };

    [Fact]
    public void FixtureCases()
    {
        var root = Fixture();
        Assert.Equal(TvAppSources.MinPlayVersion, Text(root, "minPlayVersion"));
        Assert.Equal(Items(root, "unmarkedPlayVersions").Select(v => v.GetString()!).Order(), TvAppSources.UnmarkedPlayVersions.Order());
        foreach (var item in Items(root, "sources"))
            Assert.Equal((Text(item, "name"), Source(Text(item, "source"))),
                (Text(item, "name"), TvAppSources.Of(Text(item, "version")!, Flag(item, "evidence"), Known(item))));
        foreach (var item in Items(root, "decisions"))
        {
            var source = Source(Text(item, "source"));
            Assert.Equal(Flag(item, "suggests"), TvAppSources.SuggestsUpdate(Text(item, "version")!, Text(item, "bundled")!, source));
            Assert.Equal(Text(item, "log"), TvAppSources.LogLine(Text(item, "version")!, Text(item, "bundled")!, source));
        }
        foreach (var item in Items(root, "latest"))
            Assert.Equal((Text(item, "name"), Text(item, "latest")),
                (Text(item, "name"), TvAppSources.LatestFor(Platform(Text(item, "platform")), Text(item, "version")!,
                    Flag(item, "reportsPlay") == true, Text(item, "bundled")!, Known(item))));
    }
}
