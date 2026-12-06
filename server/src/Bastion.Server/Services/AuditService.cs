using System.Globalization;
using System.Text.Json.Nodes;
using Bastion.Server.Auth;
using Bastion.Server.Common;
using Bastion.Server.Data;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

namespace Bastion.Server.Services;

public sealed record Actor(Guid Id, string Email)
{
    public static Actor Of(User u) => new(u.Id, u.Email);
}

public sealed record AuditEntry(
    string Action,
    Guid? TenantId = null,
    Actor? Actor = null,
    string? TargetType = null,
    string? TargetId = null,
    object? Metadata = null,
    RequestMeta? Meta = null);

public sealed record AuditHead(string Id, string Hash, string At);

public sealed record ChainResult(
    bool Ok,
    int Checked,
    int LegacyEntries,
    string? BrokenAt,
    string? Reason,
    AuditHead? Head,
    bool? AnchorOk);

/// <summary>
/// Manipulationssicheres Audit-Log: Jeder Eintrag enthält den HMAC seines Vorgängers (Hash-Kette, Schlüssel aus APP_SECRET).
/// Zusätzlich verhindert ein Datenbank-Trigger UPDATE/DELETE/TRUNCATE, und das Datenbankkonto der Anwendung darf nur anhängen.
/// </summary>
public sealed class AuditService(IDbContextFactory<BastionDb> dbFactory, BastionDb requestDb, CryptoUtil crypto, ILogger<AuditService> logger) : IAsyncDisposable, IDisposable
{
    // Eigener Datenbankkontext: Ein Audit-Eintrag speichert nie versehentlich offene Änderungen des Aufrufers mit
    private BastionDb? ownDb;
    private BastionDb db => ownDb ??= dbFactory.CreateDbContext();

    /// <summary>In ändernden Anfragen gesammelte Einträge (siehe <see cref="RequestTransactionFilter"/>); null = sofort schreiben.</summary>
    private List<(AuditEntry Entry, DateTime At)>? deferred;

    public ValueTask DisposeAsync() => ownDb?.DisposeAsync() ?? ValueTask.CompletedTask;
    public void Dispose() => ownDb?.Dispose();

    public const string Genesis = "0000000000000000000000000000000000000000000000000000000000000000";
    private const long AuditLockId = 7_420_001;
    /// <summary>Ab Version h1: HMAC mit Schlüssel aus APP_SECRET über alle Felder.</summary>
    public const string HmacPrefix = "h1:";
    public const string BaselineKey = "audit.baseline";

    public static string Iso(DateTime t) => t.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);

    /// <summary>Auf Millisekunden gekürzt, damit der aus der Datenbank gelesene Zeitpunkt denselben Hash ergibt.</summary>
    public static DateTime TruncateMs(DateTime t) => new(t.Ticks - t.Ticks % TimeSpan.TicksPerMillisecond, DateTimeKind.Utc);

    public string EntryHash(string prevHash, AuditLog e)
    {
        var fields = new JsonArray(
            prevHash,
            Iso(e.CreatedAt),
            e.TenantId?.ToString() ?? "",
            e.ActorId?.ToString() ?? "",
            e.Action,
            e.TargetType ?? "",
            e.TargetId ?? "",
            Json.Stable(Json.Parse(e.Metadata)),
            e.Ip ?? "",
            e.ActorEmail ?? "",
            e.UserAgent ?? "");
        return HmacPrefix + crypto.AuditMac(Json.Stable(fields));
    }

    /// <summary>
    /// Schreibt einen Audit-Eintrag. In einer ändernden Anfrage wird er gesammelt und zusammen mit deren Änderungen in
    /// derselben Transaktion geschrieben; sonst (lesende Anfragen, Hintergrunddienste) sofort.
    /// </summary>
    public async Task Log(AuditEntry entry)
    {
        var at = TruncateMs(DateTime.UtcNow);
        if (deferred is not null)
        {
            deferred.Add((entry, at));
            return;
        }
        await Write([(entry, at)], null);
    }

    /// <summary>Ab jetzt Einträge sammeln, bis <see cref="FlushDeferred"/> sie in die Transaktion der Anfrage schreibt.</summary>
    public void DeferToRequestTransaction() => deferred ??= [];

    /// <summary>
    /// Gesammelte Einträge in der laufenden Transaktion der Anfrage schreiben (unmittelbar vor deren Bestätigung).
    /// Die Einträge bleiben gesammelt, bis die Transaktion bestätigt ist (<see cref="DiscardDeferred"/>): Scheitert Schreiben
    /// oder Bestätigen, kann <see cref="FlushDeferredStandalone"/> sie noch eigenständig nachtragen.
    /// </summary>
    public async Task FlushDeferred()
    {
        if (deferred is not { Count: > 0 }) return;
        var tx = requestDb.Database.CurrentTransaction ?? throw new InvalidOperationException("Keine Transaktion der Anfrage");
        await Write(deferred.ToList(), tx);
    }

    /// <summary>Gesammelte Einträge eigenständig schreiben, nachdem die Transaktion der Anfrage nicht bestätigt werden konnte.</summary>
    public async Task FlushDeferredStandalone()
    {
        var items = TakeDeferred();
        if (items.Count > 0) await Write(items, null);
    }

    /// <summary>Gesammelte Einträge verwerfen (Anfrage zurückgerollt: sie beschrieben nicht Geschehenes).</summary>
    public void DiscardDeferred() => deferred?.Clear();

    private List<(AuditEntry Entry, DateTime At)> TakeDeferred()
    {
        var items = deferred?.ToList() ?? [];
        deferred?.Clear();
        return items;
    }

    /// <summary>
    /// Hängt Einträge an die Hash-Kette an. Ohne <paramref name="join"/> in eigener Transaktion; sonst in der übergebenen
    /// Transaktion der Anfrage (eigener Kontext auf derselben Verbindung, damit keine offenen Änderungen mitgespeichert werden).
    /// </summary>
    private async Task Write(IReadOnlyList<(AuditEntry Entry, DateTime At)> items, IDbContextTransaction? join)
    {
        try
        {
            if (join is null)
            {
                await using var tx = await db.Database.BeginTransactionAsync();
                await AppendRows(db, items);
                await tx.CommitAsync();
                return;
            }
            await using var ctx = dbFactory.CreateDbContext();
            ctx.Database.SetDbConnection(requestDb.Database.GetDbConnection(), contextOwnsConnection: false);
            await ctx.Database.UseTransactionAsync(join.GetDbTransaction());
            await AppendRows(ctx, items);
        }
        catch (Exception e)
        {
            // Audit-Fehler dürfen nicht unbemerkt bleiben
            logger.LogError(e, "Audit-Eintrag konnte nicht geschrieben werden: {Actions}", string.Join(", ", items.Select(i => i.Entry.Action)));
            throw;
        }
    }

    private async Task AppendRows(BastionDb target, IReadOnlyList<(AuditEntry Entry, DateTime At)> items)
    {
        await target.Database.ExecuteSqlAsync($"SELECT pg_advisory_xact_lock({AuditLockId})");
        var prevHash = await target.AuditLogs.OrderByDescending(a => a.Id).Select(a => a.Hash).FirstOrDefaultAsync() ?? Genesis;
        foreach (var (entry, at) in items)
        {
            // Über JSON normalisiert, damit der Hash genau dem gespeicherten (und später gelesenen) JSONB-Wert entspricht
            var metadata = entry.Metadata is null ? null : Json.Stable(Json.Parse(Json.SerializeCompact(entry.Metadata)));
            var row = new AuditLog
            {
                CreatedAt = at,
                TenantId = entry.TenantId,
                ActorId = entry.Actor?.Id,
                ActorEmail = entry.Actor?.Email,
                Action = entry.Action,
                TargetType = entry.TargetType,
                TargetId = entry.TargetId,
                Metadata = metadata == "null" ? null : metadata,
                Ip = entry.Meta?.Ip,
                UserAgent = entry.Meta?.UserAgent,
                PrevHash = prevHash,
            };
            row.Hash = EntryHash(prevHash, row);
            target.AuditLogs.Add(row);
            // Einzeln speichern: Die Reihenfolge der IDs muss der Kette entsprechen
            await target.SaveChangesAsync();
            target.Entry(row).State = EntityState.Detached;
            prevHash = row.Hash;
        }
    }

    public async Task<AuditHead?> Head()
    {
        var row = await db.AuditLogs.AsNoTracking().OrderByDescending(a => a.Id).Select(a => new { a.Id, a.Hash, a.CreatedAt }).FirstOrDefaultAsync();
        return row is null ? null : new AuditHead(row.Id.ToString(CultureInfo.InvariantCulture), row.Hash, Iso(row.CreatedAt));
    }

    /// <summary>Zustand der Audit-Grundlinie für ältere Einträge ohne HMAC.</summary>
    internal enum BaselineState { Missing, Invalid, Valid }

    internal sealed record BaselineInfo(BaselineState State, int LegacyMax = 0);

    internal static BaselineInfo ParseBaseline(string? raw, CryptoUtil crypto)
    {
        if (raw is null) return new BaselineInfo(BaselineState.Missing);
        JsonNode? parsed;
        try { parsed = Json.Parse(raw); }
        catch (System.Text.Json.JsonException) { return new BaselineInfo(BaselineState.Invalid); }
        if (parsed is not JsonObject v) return new BaselineInfo(BaselineState.Invalid);
        if (v["legacyMax"] is not JsonValue lm || !lm.TryGetValue<int>(out var legacyMax) || legacyMax < 0) return new BaselineInfo(BaselineState.Invalid);
        if (v["mac"] is not JsonValue mv || !mv.TryGetValue<string>(out var mac)) return new BaselineInfo(BaselineState.Invalid);
        return CryptoUtil.SafeEqual(mac, crypto.AuditMac($"bastion:audit-baseline:v1:{legacyMax}"))
            ? new BaselineInfo(BaselineState.Valid, legacyMax)
            : new BaselineInfo(BaselineState.Invalid);
    }

    internal static string? EvaluateBaseline(BaselineInfo baseline, int legacy) => baseline.State switch
    {
        BaselineState.Invalid => "BASELINE_INVALID",
        BaselineState.Missing when legacy > 0 => "BASELINE_MISSING",
        BaselineState.Valid when legacy > baseline.LegacyMax => "LEGACY_ABOVE_BASELINE",
        _ => null,
    };

    /// <summary>
    /// Grundlinie der ungeschlüsselten Alt-Einträge, einmalig festgehalten und mit APP_SECRET signiert. In einer neu
    /// angelegten Datenbank ist sie 0: Wer mit Datenbankzugriff Einträge ohne HMAC einschleust, überschreitet sie.
    /// Liegen ohne Grundlinie bereits Einträge ohne HMAC vor, wird sie nicht automatisch neu signiert.
    /// </summary>
    public async Task EnsureBaseline()
    {
        if (await db.SystemSettings.AnyAsync(s => s.Key == BaselineKey)) return;
        var legacy = await db.AuditLogs.CountAsync(a => !a.Hash.StartsWith(HmacPrefix));
        if (legacy > 0)
        {
            logger.LogCritical("Audit-Grundlinie fehlt, obwohl {Count} Einträge ohne HMAC vorliegen; Grundlinie wird nicht automatisch angelegt.", legacy);
            return;
        }
        db.SystemSettings.Add(new SystemSetting
        {
            Key = BaselineKey,
            Value = Json.Serialize(new { legacyMax = 0, mac = crypto.AuditMac("bastion:audit-baseline:v1:0") }),
        });
        try { await db.SaveChangesAsync(); } catch (DbUpdateException) { /* parallel angelegt */ }
    }

    private async Task<BaselineInfo> Baseline()
    {
        var row = await db.SystemSettings.AsNoTracking().FirstOrDefaultAsync(s => s.Key == BaselineKey);
        return ParseBaseline(row?.Value, crypto);
    }

    /// <summary>
    /// Prüft die Kette. Einträge ohne HMAC sind nur bis zur festgehaltenen Grundlinie zulässig. Mit <paramref name="anchor"/>
    /// (z. B. aus einem Notfall-Backup oder dem Server-Log) wird zusätzlich geprüft, dass dieser frühere Kettenkopf
    /// unverändert enthalten ist – so fällt auch ein Abschneiden am Ende auf.
    /// </summary>
    public async Task<ChainResult> VerifyChain(string? anchorId = null, string? anchorHash = null)
    {
        var (ok, chk, legacy, brokenAt) = await WalkChain();
        var head = await Head();
        if (!ok) return new ChainResult(false, chk, legacy, brokenAt, "CHAIN_BROKEN", head, null);
        if (EvaluateBaseline(await Baseline(), legacy) is { } reason)
            return new ChainResult(false, chk, legacy, null, reason, head, null);
        if (anchorId is not null && anchorHash is not null)
        {
            string? hash = null;
            if (anchorId.Length is > 0 and < 19 && anchorId.All(char.IsAsciiDigit))
            {
                var id = long.Parse(anchorId, CultureInfo.InvariantCulture);
                hash = await db.AuditLogs.Where(a => a.Id == id).Select(a => a.Hash).FirstOrDefaultAsync();
            }
            var anchorOk = hash is not null && hash == anchorHash;
            return anchorOk
                ? new ChainResult(true, chk, legacy, null, null, head, true)
                : new ChainResult(false, chk, legacy, null, "ANCHOR_MISMATCH", head, false);
        }
        return new ChainResult(true, chk, legacy, null, null, head, null);
    }

    private async Task<(bool Ok, int Checked, int Legacy, string? BrokenAt)> WalkChain()
    {
        var prev = Genesis;
        var chk = 0;
        var legacy = 0;
        var keyed = false;
        long cursor = 0;
        while (true)
        {
            var batch = await db.AuditLogs.AsNoTracking().Where(a => a.Id > cursor).OrderBy(a => a.Id).Take(1000).ToListAsync();
            if (batch.Count == 0) break;
            foreach (var row in batch)
            {
                var isKeyed = row.Hash.StartsWith(HmacPrefix, StringComparison.Ordinal);
                // Einträge ohne HMAC lassen sich nicht prüfen; sie zählen gegen die Grundlinie und dürfen nur am Anfang stehen
                var hashOk = !isKeyed || row.Hash == EntryHash(prev, row);
                if (row.PrevHash != prev || !hashOk || (keyed && !isKeyed))
                    return (false, chk, legacy, row.Id.ToString(CultureInfo.InvariantCulture));
                keyed |= isKeyed;
                if (!isKeyed) legacy++;
                prev = row.Hash;
                chk++;
            }
            cursor = batch[^1].Id;
        }
        return (true, chk, legacy, null);
    }

    public async Task<List<object>> List(Guid? tenantId, bool filterTenant, string? action, string? before, int? limit)
    {
        var q = db.AuditLogs.AsNoTracking().AsQueryable();
        if (filterTenant) q = q.Where(a => a.TenantId == tenantId);
        if (!string.IsNullOrEmpty(action)) q = q.Where(a => a.Action.StartsWith(action));
        if (!string.IsNullOrEmpty(before))
        {
            if (!long.TryParse(before, NumberStyles.None, CultureInfo.InvariantCulture, out var b)) throw ApiException.BadRequest("VALIDATION_FAILED");
            q = q.Where(a => a.Id < b);
        }
        var rows = await q.OrderByDescending(a => a.Id).Take(Math.Min(limit ?? 50, 200)).ToListAsync();
        return rows.Select(ToDto).ToList();
    }

    public static object ToDto(AuditLog r) => new
    {
        id = r.Id.ToString(CultureInfo.InvariantCulture),
        tenantId = r.TenantId,
        actorId = r.ActorId,
        actorEmail = r.ActorEmail,
        action = r.Action,
        targetType = r.TargetType,
        targetId = r.TargetId,
        metadata = Json.Parse(r.Metadata),
        ip = r.Ip,
        userAgent = r.UserAgent,
        createdAt = r.CreatedAt,
        prevHash = r.PrevHash,
        hash = r.Hash,
    };
}

/// <summary>Setzt beim Start die Audit-Grundlinie und schreibt den Kettenkopf stündlich ins Server-Log (externer Anker).</summary>
public sealed class AuditHeadLogger(IServiceScopeFactory scopes, ILogger<AuditHeadLogger> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using (var scope = scopes.CreateScope())
        {
            try { await scope.ServiceProvider.GetRequiredService<AuditService>().EnsureBaseline(); }
            catch (Exception e) { logger.LogError("Audit-Grundlinie konnte nicht gesetzt werden: {Message}", e.Message); }
        }
        await LogHead();
        using var timer = new PeriodicTimer(TimeSpan.FromHours(1));
        while (await timer.WaitForNextTickAsync(stop)) await LogHead();
    }

    private async Task LogHead()
    {
        try
        {
            using var scope = scopes.CreateScope();
            var h = await scope.ServiceProvider.GetRequiredService<AuditService>().Head();
            if (h is not null) logger.LogInformation("Audit-Kettenkopf: Eintrag {Id}, {Hash}", h.Id, h.Hash);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            logger.LogWarning("Audit-Kettenkopf nicht lesbar: {Message}", e.Message);
        }
    }
}
