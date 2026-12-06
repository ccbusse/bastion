using Bastion.Server.Data;
using Bastion.Server.Services;
using Microsoft.AspNetCore.Mvc.Filters;

namespace Bastion.Server.Common;

/// <summary>
/// Markiert Endpunkte ohne eigene Anfragetransaktion (z. B. reine Lese-POSTs oder langlaufende Netzwerktests), damit
/// keine Datenbankverbindung während externer Netzwerkanfragen belegt bleibt. Eventuelle Audit-Einträge werden einzeln geschrieben.
/// </summary>
[AttributeUsage(AttributeTargets.Method | AttributeTargets.Class)]
public sealed class NoTransactionAttribute : Attribute;

/// <summary>
/// Jede ändernde Anfrage (alles außer GET, HEAD, OPTIONS und <see cref="NoTransactionAttribute"/>) läuft in einer
/// Datenbank-Transaktion, und ihre Audit-Einträge werden in derselben Transaktion geschrieben: Gelingt das Protokollieren
/// nicht, wird auch die Änderung zurückgerollt, statt ohne Eintrag im Audit-Log bestehen zu bleiben.
/// - Erfolg und erwartete Fehler (<see cref="ApiException"/>, z. B. falsches Passwort): Audit-Einträge schreiben, dann
///   bestätigen. Änderungen vor einem erwarteten Fehler bleiben wie bisher erhalten (z. B. Zähler für Fehlversuche).
/// - Unerwartete Fehler: alles zurückrollen, gesammelte Audit-Einträge und E-Mail-Benachrichtigungen verwerfen.
/// Die Audit-Einträge kommen erst unmittelbar vor dem Bestätigen in die Hash-Kette; deren Sperre wird also zuletzt
/// genommen und sofort wieder freigegeben. E-Mail-Benachrichtigungen werden erst nach dem Commit versendet.
/// </summary>
public sealed class RequestTransactionFilter(BastionDb db, AuditService audit, MailService mail, ILogger<RequestTransactionFilter> logger) : IAsyncActionFilter
{
    public async Task OnActionExecutionAsync(ActionExecutingContext ctx, ActionExecutionDelegate next)
    {
        var method = ctx.HttpContext.Request.Method;
        if (HttpMethods.IsGet(method) || HttpMethods.IsHead(method) || HttpMethods.IsOptions(method)
            || ctx.ActionDescriptor.EndpointMetadata.OfType<NoTransactionAttribute>().Any())
        {
            await next();
            return;
        }

        audit.DeferToRequestTransaction();
        mail.DeferNotices();
        await using var tx = await db.Database.BeginTransactionAsync();
        var executed = await next();
        var expected = executed.Exception is ApiException;
        if (executed.Exception is not null && !expected)
        {
            await tx.RollbackAsync();
            audit.DiscardDeferred();
            mail.DiscardNotices();
            return;
        }
        try
        {
            await audit.FlushDeferred();
            await tx.CommitAsync();
            // Erst jetzt stehen die Einträge sicher in der Kette
            audit.DiscardDeferred();
        }
        catch (Exception e) when (expected)
        {
            // Die Transaktion ist schon abgebrochen (z. B. ein Datenbankfehler, der als erwarteter Fehler gemeldet wird):
            // zurückrollen und die Audit-Einträge (etwa über den Fehlversuch) eigenständig schreiben. Der ursprüngliche
            // Fehler geht wie gewohnt an den Client.
            logger.LogWarning(e, "Transaktion nach erwartetem Fehler nicht bestätigt; Audit-Einträge werden einzeln geschrieben");
            try
            {
                await tx.RollbackAsync();
            }
            catch (Exception rollbackError)
            {
                // Nach einem gescheiterten Commit ist die Transaktion womöglich schon beendet
                logger.LogDebug(rollbackError, "Rollback nach gescheitertem Commit");
            }
            mail.DiscardNotices();
            await audit.FlushDeferredStandalone();
            return;
        }
        // E-Mail-Benachrichtigungen erst nach dem Commit senden (keine offene DB-Transaktion während SMTP)
        await mail.FlushNoticesAsync();
    }
}
