// SPDX-License-Identifier: AGPL-3.0-only

using System.Globalization;
using CouchSubs.Core;

namespace CouchSubs.Shell;

/// <summary>Geçmiş'teki gün başlığı (Mac HistoryPage.dayHeader ile aynı): Bugün, Dün ya da gün adıyla tarih.</summary>
public static class HistoryDay
{
    public static string Title(DateOnly day, DateOnly today, Localizer text) =>
        day == today ? text["Today"]
        : day == today.AddDays(-1) ? text["Yesterday"]
        : day.ToString("D", Culture(text.Language));

    /// <summary>Tarih arayüzün dilinde yazılır; Windows aynı dildeyse kullanıcının bölgesel biçimiyle.</summary>
    private static CultureInfo Culture(string language) =>
        CultureInfo.CurrentCulture.TwoLetterISOLanguageName == language ? CultureInfo.CurrentCulture
        : CultureInfo.GetCultureInfo(language == "tr" ? "tr-TR" : "en-US");
}
