using System;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using TelcellTickets.Api.Data;

#nullable disable

namespace TelcellTickets.Api.Migrations
{
    /// <inheritdoc />
    [DbContext(typeof(AppDbContext))]
    [Migration("20260705100000_AddEventLifecycle")]
    public partial class AddEventLifecycle : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Status добавляют ДВЕ миграции из разных веток (эта и
            // AddOrganizersAndEventStatus) — поэтому IF NOT EXISTS, чтобы
            // цепочка применялась в любом порядке и на любой базе.
            // Дефолт 'Published' — соответствует EventStatus.Published в модели.
            migrationBuilder.Sql(
                "ALTER TABLE \"Events\" ADD COLUMN IF NOT EXISTS \"Status\" text NOT NULL DEFAULT 'Published';");

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "NewStartsAt",
                table: "Events",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "DecisionDeadline",
                table: "Events",
                type: "timestamp with time zone",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(
                "ALTER TABLE \"Events\" DROP COLUMN IF EXISTS \"Status\";");

            migrationBuilder.DropColumn(
                name: "NewStartsAt",
                table: "Events");

            migrationBuilder.DropColumn(
                name: "DecisionDeadline",
                table: "Events");
        }
    }
}
