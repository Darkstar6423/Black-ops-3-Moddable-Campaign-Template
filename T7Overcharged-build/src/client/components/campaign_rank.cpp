#include <std_include.hpp>

#include "loader/component_loader.hpp"
#include "game/game.hpp"
#include "havok/hks_api.hpp"
#include "havok/lua_api.hpp"

#include <climits>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>

namespace
{
	constexpr const char* SAVE_FILE_NAME = "cp_test_leveling.txt";
	constexpr const char* XP_DVAR = "cp_test_leveling_xp";
	constexpr const char* KITS_DVAR = "cp_test_leveling_kits";
	constexpr const char* WEAPON_XP_DVAR = "cp_test_leveling_weaponxp";
	constexpr const char* WEAPON_KILLS_DVAR = "cp_test_leveling_weaponkills";
	constexpr const char* CHALLENGES_DVAR = "cp_test_leveling_challenges";
	constexpr const char* COLLECTIBLES_DVAR = "cp_test_leveling_collectibles";
	constexpr const char* KIT_RESTORE_DVAR = "cp_test_leveling_kits_restore";
	constexpr const char* LOADED_DVAR = "cp_test_leveling_loaded";
	constexpr const char* PURCHASED_ITEMS_DVAR = "cp_test_purchased_items";
	constexpr size_t MAX_PURCHASED_ITEMS = 256;
	constexpr size_t MAX_WEAPON_XP_ENTRIES = 512;
	constexpr size_t MAX_WEAPON_KILL_ENTRIES = 512;
	constexpr size_t MAX_CHALLENGE_ENTRIES = 128;
	constexpr size_t MAX_COLLECTIBLE_ENTRIES = 256;
	constexpr size_t MAX_MAP_ENTRIES = 64;
	constexpr size_t MAX_MAP_NAME = 64;
	constexpr long long MAX_DIFFICULTY = 4;
	// Must hold every serialized field at its maximum size (see serialize()).
	constexpr size_t SAVE_BUFFER_SIZE = 65536;

	std::mutex save_mutex;
	char configured_save_path[MAX_PATH] = {};

	struct saved_rank
	{
		bool valid = false;
		long long xp = 0;
		long long kits = 0;
		long long weaponxp = 0;
		long long weapon_item[MAX_WEAPON_XP_ENTRIES] = {};
		long long weapon_xp[MAX_WEAPON_XP_ENTRIES] = {};
		size_t weapon_count = 0;
		long long weapon_kill_item[MAX_WEAPON_KILL_ENTRIES] = {};
		long long weapon_kill_count[MAX_WEAPON_KILL_ENTRIES] = {};
		size_t weapon_kill_entry_count = 0;
		long long challenge_id[MAX_CHALLENGE_ENTRIES] = {};
		long long challenge_count[MAX_CHALLENGE_ENTRIES] = {};
		size_t challenge_count_entries = 0;
		long long purchased[MAX_PURCHASED_ITEMS] = {};
		size_t purchased_count = 0;
		char collectible_map[MAX_COLLECTIBLE_ENTRIES][64] = {};
		long long collectible_index[MAX_COLLECTIBLE_ENTRIES] = {};
		size_t collectible_count_entries = 0;
		char completed_map[MAX_MAP_ENTRIES][MAX_MAP_NAME] = {};
		long long completed_difficulty[MAX_MAP_ENTRIES] = {};
		size_t completed_map_count = 0;
	};

	void game_folder(char* output, size_t size)
	{
		output[0] = '\0';

		char path[MAX_PATH] = {};
		const DWORD length = GetModuleFileNameA(nullptr, path, MAX_PATH);
		if (length == 0 || length >= MAX_PATH)
		{
			return;
		}

		char* separator = strrchr(path, '\\');
		char* forward_separator = strrchr(path, '/');
		if (forward_separator != nullptr && (separator == nullptr || forward_separator > separator))
		{
			separator = forward_separator;
		}

		if (separator == nullptr)
		{
			strncpy_s(output, size, path, _TRUNCATE);
			return;
		}

		const size_t folder_length = static_cast<size_t>(separator - path);
		const size_t copied = folder_length < size ? folder_length : size - 1;
		memcpy(output, path, copied);
		output[copied] = '\0';
	}

	bool is_directory(const char* path)
	{
		const DWORD attributes = GetFileAttributesA(path);
		return attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
	}

	void players_path(char* output, size_t size)
	{
		char current[MAX_PATH] = {};
		const DWORD length = GetCurrentDirectoryA(MAX_PATH, current);
		if (length > 0 && length < MAX_PATH)
		{
			size_t current_length = length;
			if (current[current_length - 1] != '\\' && current[current_length - 1] != '/' &&
				current_length + 1 < MAX_PATH)
			{
				current[current_length++] = '\\';
				current[current_length] = '\0';
			}

			if (current_length + 7 < MAX_PATH)
			{
				strcat_s(current, current_length + 8, "players");
				if (is_directory(current))
				{
					strncpy_s(output, size, current, _TRUNCATE);
					return;
				}
			}
		}

		char folder[MAX_PATH] = {};
		game_folder(folder, sizeof(folder));
		_snprintf_s(output, size, _TRUNCATE, "%s\\players", folder);
	}

	bool is_absolute_path(const char* path)
	{
		return path != nullptr && path[0] != '\0' &&
			(path[0] == '\\' || path[0] == '/' || (path[1] == ':'));
	}

	void save_path(char* output, size_t size)
	{
		if (configured_save_path[0] == '\0')
		{
			char players[MAX_PATH] = {};
			players_path(players, sizeof(players));
			_snprintf_s(output, size, _TRUNCATE, "%s\\%s", players, SAVE_FILE_NAME);
			return;
		}

		if (is_absolute_path(configured_save_path))
		{
			strncpy_s(output, size, configured_save_path, _TRUNCATE);
			return;
		}

		char folder[MAX_PATH] = {};
		game_folder(folder, sizeof(folder));
		_snprintf_s(output, size, _TRUNCATE, "%s\\%s", folder, configured_save_path);
	}

	void parent_path(char* output, size_t size, const char* path)
	{
		output[0] = '\0';

		const char* separator = strrchr(path, '\\');
		const char* forward_separator = strrchr(path, '/');
		if (forward_separator != nullptr && (separator == nullptr || forward_separator > separator))
		{
			separator = forward_separator;
		}

		if (separator == nullptr)
		{
			return;
		}

		const size_t length = static_cast<size_t>(separator - path);
		const size_t copied = length < size ? length : size - 1;
		memcpy(output, path, copied);
		output[copied] = '\0';
	}

	void create_directories(const char* path)
	{
		char current[MAX_PATH] = {};
		size_t length = 0;

		for (size_t index = 0; path[index] != '\0' && length + 1 < MAX_PATH; ++index)
		{
			current[length++] = path[index];
			current[length] = '\0';

			if ((path[index] == '\\' || path[index] == '/') && length > 1)
			{
				CreateDirectoryA(current, nullptr);
			}
		}
	}

	bool __declspec(noinline) read_path(const char* path, char* buffer, size_t size, size_t* bytes_read)
	{
		buffer[0] = '\0';
		*bytes_read = 0;

		HANDLE file = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
			OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
		if (file == INVALID_HANDLE_VALUE)
		{
			return false;
		}

		DWORD read = 0;
		const BOOL ok = ReadFile(file, buffer, static_cast<DWORD>(size - 1), &read, nullptr);
		CloseHandle(file);

		if (!ok)
		{
			buffer[0] = '\0';
			return false;
		}

		buffer[read] = '\0';
		*bytes_read = read;
		return true;
	}

	bool __declspec(noinline) write_path(const char* path, const char* data, size_t size)
	{
		char directory[MAX_PATH] = {};
		parent_path(directory, sizeof(directory), path);
		if (directory[0] != '\0')
		{
			create_directories(directory);
		}

		HANDLE file = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
			CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
		if (file == INVALID_HANDLE_VALUE)
		{
			return false;
		}

		DWORD written = 0;
		const BOOL ok = WriteFile(file, data, static_cast<DWORD>(size), &written, nullptr);
		CloseHandle(file);
		return ok && written == size;
	}

	long long parse_decimal(const char* begin, const char* end)
	{
		while (begin < end && (*begin == ' ' || *begin == '\t'))
		{
			++begin;
		}
		while (end > begin && (end[-1] == ' ' || end[-1] == '\t'))
		{
			--end;
		}

		bool negative = false;
		if (begin < end && (*begin == '-' || *begin == '+'))
		{
			negative = *begin == '-';
			++begin;
		}

		if (begin == end)
		{
			return 0;
		}

		unsigned long long value = 0;
		for (const char* current = begin; current < end; ++current)
		{
			if (*current < '0' || *current > '9')
			{
				return 0;
			}
			value = value * 10 + static_cast<unsigned long long>(*current - '0');
		}

		if (negative)
		{
			if (value > static_cast<unsigned long long>(LLONG_MAX) + 1ULL)
			{
				return LLONG_MIN;
			}
			return value == static_cast<unsigned long long>(LLONG_MAX) + 1ULL
				? LLONG_MIN
				: -static_cast<long long>(value);
		}

		return value > static_cast<unsigned long long>(LLONG_MAX)
			? LLONG_MAX
			: static_cast<long long>(value);
	}

	long long parse_value(const char* data, size_t size, const char* key)
	{
		const size_t key_length = strlen(key);
		size_t position = 0;

		while (position < size)
		{
			size_t end = position;
			while (end < size && data[end] != '\r' && data[end] != '\n')
			{
				++end;
			}

			const size_t line_length = end - position;
			if (line_length > key_length && data[position + key_length] == '=' &&
				memcmp(data + position, key, key_length) == 0)
			{
				return parse_decimal(data + position + key_length + 1, data + end);
			}

			position = end;
			while (position < size && (data[position] == '\r' || data[position] == '\n'))
			{
				++position;
			}
		}

		return 0;
	}

	bool parse_value_text(const char* data, size_t size, const char* key, const char** begin, const char** end)
	{
		const size_t key_length = strlen(key);
		size_t position = 0;

		while (position < size)
		{
			size_t line_end = position;
			while (line_end < size && data[line_end] != '\r' && data[line_end] != '\n')
			{
				++line_end;
			}

			const size_t line_length = line_end - position;
			if (line_length > key_length && data[position + key_length] == '=' &&
				memcmp(data + position, key, key_length) == 0)
			{
				*begin = data + position + key_length + 1;
				*end = data + line_end;
				return true;
			}

			position = line_end;
			while (position < size && (data[position] == '\r' || data[position] == '\n'))
			{
				++position;
			}
		}

		return false;
	}

	void set_weapon_xp(saved_rank& saved, long long item, long long xp)
	{
		if (item < 0 || xp < 0)
		{
			return;
		}
		for (size_t index = 0; index < saved.weapon_count; ++index)
		{
			if (saved.weapon_item[index] == item)
			{
				saved.weapon_xp[index] = xp;
				return;
			}
		}
		if (saved.weapon_count < MAX_WEAPON_XP_ENTRIES)
		{
			saved.weapon_item[saved.weapon_count] = item;
			saved.weapon_xp[saved.weapon_count] = xp;
			++saved.weapon_count;
		}
	}

	long long get_weapon_xp(const saved_rank& saved, long long item)
	{
		if (item < 0)
		{
			return 0;
		}
		for (size_t index = 0; index < saved.weapon_count; ++index)
		{
			if (saved.weapon_item[index] == item)
			{
				return saved.weapon_xp[index];
			}
		}
		return 0;
	}

	void parse_weapon_xp(const char* data, size_t size, saved_rank& saved)
	{
		const char* begin = nullptr;
		const char* end = nullptr;
		if (!parse_value_text(data, size, "weaponxp", &begin, &end))
		{
			return;
		}

		bool has_pair = false;
		for (const char* current = begin; current < end; ++current)
		{
			if (*current == ':')
			{
				has_pair = true;
				break;
			}
		}

		// Legacy format: weaponxp=<single number>. Keep it as a shared fallback for item -1.
		if (!has_pair)
		{
			const long long value = parse_decimal(begin, end);
			if (value > 0)
			{
				saved.weaponxp = value;
				set_weapon_xp(saved, -1, value);
			}
			return;
		}

		while (begin < end)
		{
			const char* comma = begin;
			while (comma < end && *comma != ',')
			{
				++comma;
			}

			const char* colon = begin;
			while (colon < comma && *colon != ':')
			{
				++colon;
			}
			if (colon < comma)
			{
				const long long item = parse_decimal(begin, colon);
				const long long xp = parse_decimal(colon + 1, comma);
				if (item >= 0 && xp >= 0)
				{
					set_weapon_xp(saved, item, xp);
				}
			}

			begin = comma < end ? comma + 1 : end;
		}

		saved.weaponxp = get_weapon_xp(saved, -1);
	}

	void set_weapon_kills(saved_rank& saved, long long item, long long kills)
	{
		if (item < 0 || kills < 0)
		{
			return;
		}
		for (size_t index = 0; index < saved.weapon_kill_entry_count; ++index)
		{
			if (saved.weapon_kill_item[index] == item)
			{
				saved.weapon_kill_count[index] = kills;
				return;
			}
		}
		if (saved.weapon_kill_entry_count < MAX_WEAPON_KILL_ENTRIES)
		{
			saved.weapon_kill_item[saved.weapon_kill_entry_count] = item;
			saved.weapon_kill_count[saved.weapon_kill_entry_count] = kills;
			++saved.weapon_kill_entry_count;
		}
	}

	long long get_weapon_kills(const saved_rank& saved, long long item)
	{
		if (item < 0)
		{
			return 0;
		}
		for (size_t index = 0; index < saved.weapon_kill_entry_count; ++index)
		{
			if (saved.weapon_kill_item[index] == item)
			{
				return saved.weapon_kill_count[index];
			}
		}
		return 0;
	}

	void parse_weapon_kills(const char* data, size_t size, saved_rank& saved)
	{
		const char* begin = nullptr;
		const char* end = nullptr;
		if (!parse_value_text(data, size, "weaponkills", &begin, &end))
		{
			return;
		}
		while (begin < end)
		{
			const char* comma = begin;
			while (comma < end && *comma != ',')
			{
				++comma;
			}
			const char* colon = begin;
			while (colon < comma && *colon != ':')
			{
				++colon;
			}
			if (colon < comma)
			{
				const long long item = parse_decimal(begin, colon);
				const long long kills = parse_decimal(colon + 1, comma);
				if (item >= 0 && kills >= 0)
				{
					set_weapon_kills(saved, item, kills);
				}
			}
			if (comma == end)
			{
				break;
			}
			begin = comma + 1;
		}
	}

	void set_challenge_count(saved_rank& saved, long long id, long long count)
	{
		if (id < 0 || count < 0)
		{
			return;
		}
		for (size_t index = 0; index < saved.challenge_count_entries; ++index)
		{
			if (saved.challenge_id[index] == id)
			{
				saved.challenge_count[index] = count;
				return;
			}
		}
		if (saved.challenge_count_entries < MAX_CHALLENGE_ENTRIES)
		{
			saved.challenge_id[saved.challenge_count_entries] = id;
			saved.challenge_count[saved.challenge_count_entries] = count;
			++saved.challenge_count_entries;
		}
	}

	long long get_challenge_count(const saved_rank& saved, long long id)
	{
		if (id < 0)
		{
			return 0;
		}
		for (size_t index = 0; index < saved.challenge_count_entries; ++index)
		{
			if (saved.challenge_id[index] == id)
			{
				return saved.challenge_count[index];
			}
		}
		return 0;
	}

	bool has_collectible(const saved_rank& saved, const char* map_name, long long index)
	{
		if (map_name == nullptr || map_name[0] == '\0' || index < 0)
		{
			return false;
		}
		for (size_t entry = 0; entry < saved.collectible_count_entries; ++entry)
		{
			if (saved.collectible_index[entry] == index &&
				strcmp(saved.collectible_map[entry], map_name) == 0)
			{
				return true;
			}
		}
		return false;
	}

	void set_collectible(saved_rank& saved, const char* map_name, long long index)
	{
		if (map_name == nullptr || map_name[0] == '\0' || index < 0 || index >= 1000)
		{
			return;
		}
		if (has_collectible(saved, map_name, index))
		{
			return;
		}
		if (saved.collectible_count_entries < MAX_COLLECTIBLE_ENTRIES)
		{
			strncpy_s(saved.collectible_map[saved.collectible_count_entries], MAX_COLLECTIBLE_ENTRIES > 0 ? 64 : 64, map_name, _TRUNCATE);
			saved.collectible_index[saved.collectible_count_entries] = index;
			++saved.collectible_count_entries;
		}
	}

	void parse_collectibles(const char* data, size_t size, saved_rank& saved)
	{
		const char* begin = nullptr;
		const char* end = nullptr;
		if (!parse_value_text(data, size, "collectibles", &begin, &end))
		{
			return;
		}
		while (begin < end)
		{
			const char* comma = begin;
			while (comma < end && *comma != ',')
			{
				++comma;
			}
			const char* dot = comma;
			while (dot > begin && *(dot - 1) != '.')
			{
				--dot;
			}
			if (dot > begin && dot <= comma)
			{
				const size_t map_length = static_cast<size_t>((dot - 1) - begin);
				if (map_length > 0 && map_length < 64)
				{
					char map_name[64] = {};
					memcpy(map_name, begin, map_length);
					map_name[map_length] = '\0';
					const long long index = parse_decimal(dot, comma);
					set_collectible(saved, map_name, index);
				}
			}
			if (comma == end)
			{
				break;
			}
			begin = comma + 1;
		}
	}

	bool is_map_name(const char* name)
	{
		if (name == nullptr || name[0] == '\0' || strlen(name) >= MAX_MAP_NAME)
		{
			return false;
		}
		// The name goes into a "name:difficulty,..." line, so keep separators out.
		for (const char* current = name; *current != '\0'; ++current)
		{
			const char c = *current;
			if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-'))
			{
				return false;
			}
		}
		return true;
	}

	// Records a completed map, keeping the highest difficulty it was finished on.
	bool set_completed_map(saved_rank& saved, const char* name, long long difficulty)
	{
		if (!is_map_name(name))
		{
			return false;
		}
		if (difficulty < 0) difficulty = 0;
		if (difficulty > MAX_DIFFICULTY) difficulty = MAX_DIFFICULTY;

		for (size_t index = 0; index < saved.completed_map_count; ++index)
		{
			if (strcmp(saved.completed_map[index], name) == 0)
			{
				if (difficulty > saved.completed_difficulty[index])
				{
					saved.completed_difficulty[index] = difficulty;
				}
				return true;
			}
		}
		if (saved.completed_map_count >= MAX_MAP_ENTRIES)
		{
			return false;
		}
		strncpy_s(saved.completed_map[saved.completed_map_count], MAX_MAP_NAME, name, _TRUNCATE);
		saved.completed_difficulty[saved.completed_map_count] = difficulty;
		++saved.completed_map_count;
		return true;
	}

	void parse_maps(const char* data, size_t size, saved_rank& saved)
	{
		const char* begin = nullptr;
		const char* end = nullptr;
		if (!parse_value_text(data, size, "maps", &begin, &end))
		{
			return;
		}
		while (begin < end)
		{
			const char* comma = begin;
			while (comma < end && *comma != ',')
			{
				++comma;
			}
			const char* colon = begin;
			while (colon < comma && *colon != ':')
			{
				++colon;
			}
			const size_t name_length = static_cast<size_t>(colon - begin);
			if (name_length > 0 && name_length < MAX_MAP_NAME)
			{
				char name[MAX_MAP_NAME] = {};
				memcpy(name, begin, name_length);
				set_completed_map(saved, name, colon < comma ? parse_decimal(colon + 1, comma) : 0);
			}
			begin = comma < end ? comma + 1 : end;
		}
	}

	void parse_challenges(const char* data, size_t size, saved_rank& saved)
	{
		const char* begin = nullptr;
		const char* end = nullptr;
		if (!parse_value_text(data, size, "challenges", &begin, &end))
		{
			return;
		}
		while (begin < end)
		{
			const char* comma = begin;
			while (comma < end && *comma != ',')
			{
				++comma;
			}
			const char* colon = begin;
			while (colon < comma && *colon != ':')
			{
				++colon;
			}
			if (colon < comma)
			{
				const long long id = parse_decimal(begin, colon);
				const long long count = parse_decimal(colon + 1, comma);
				if (id >= 0 && count >= 0)
				{
					set_challenge_count(saved, id, count);
				}
			}
			if (comma == end)
			{
				break;
			}
			begin = comma + 1;
		}
	}

	void parse_purchased(const char* data, size_t size, saved_rank& saved)
	{
		const char* begin = nullptr;
		const char* end = nullptr;
		if (!parse_value_text(data, size, "purchased", &begin, &end))
		{
			return;
		}

		while (begin < end)
		{
			const char* comma = begin;
			while (comma < end && *comma != ',')
			{
				++comma;
			}

			bool has_digit = false;
			for (const char* current = begin; current < comma; ++current)
			{
				if (*current >= '0' && *current <= '9')
				{
					has_digit = true;
					break;
				}
			}

			const long long item = has_digit ? parse_decimal(begin, comma) : -1;
			if (item >= 0 && saved.purchased_count < MAX_PURCHASED_ITEMS)
			{
				bool exists = false;
				for (size_t index = 0; index < saved.purchased_count; ++index)
				{
					if (saved.purchased[index] == item)
					{
						exists = true;
						break;
					}
				}

				if (!exists)
				{
					saved.purchased[saved.purchased_count++] = item;
				}
			}

			begin = comma < end ? comma + 1 : end;
		}
	}

	bool has_purchased_item(const saved_rank& saved, long long item)
	{
		for (size_t index = 0; index < saved.purchased_count; ++index)
		{
			if (saved.purchased[index] == item)
			{
				return true;
			}
		}
		return false;
	}

	bool add_purchased_item(saved_rank& saved, long long item)
	{
		if (has_purchased_item(saved, item))
		{
			return true;
		}
		if (saved.purchased_count >= MAX_PURCHASED_ITEMS)
		{
			return false;
		}
		saved.purchased[saved.purchased_count++] = item;
		return true;
	}

	saved_rank read_saved_rank()
	{
		std::lock_guard<std::mutex> lock(save_mutex);

		static char path[MAX_PATH];
		path[0] = '\0';
		save_path(path, sizeof(path));

		static char data[SAVE_BUFFER_SIZE];
		data[0] = '\0';
		size_t length = 0;
		read_path(path, data, sizeof(data), &length);

		saved_rank saved;
		saved.valid = true;

		if (length == 0)
		{
			return saved;
		}

		saved.xp = parse_value(data, length, "xp");
		saved.kits = parse_value(data, length, "kits");
		parse_weapon_xp(data, length, saved);
		parse_weapon_kills(data, length, saved);
		parse_challenges(data, length, saved);
		parse_purchased(data, length, saved);
		parse_collectibles(data, length, saved);
		parse_maps(data, length, saved);

		if (saved.xp < 0) saved.xp = 0;
		if (saved.kits < 0) saved.kits = 0;
		if (saved.weaponxp < 0) saved.weaponxp = 0;

		return saved;
	}

	bool serialize_weapon_xp(const saved_rank& saved, char* output, size_t size)
	{
		if (size == 0)
		{
			return false;
		}

		output[0] = '\0';
		size_t output_length = 0;

		for (size_t index = 0; index < saved.weapon_count; ++index)
		{
			if (saved.weapon_item[index] < 0 || saved.weapon_xp[index] < 0)
			{
				continue;
			}

			char value[64] = {};
			const int written = _snprintf_s(value, sizeof(value), _TRUNCATE, "%lld:%lld", saved.weapon_item[index], saved.weapon_xp[index]);
			if (written <= 0)
			{
				continue;
			}

			const size_t value_length = strlen(value);
			const size_t separator = output_length == 0 ? 0 : 1;
			if (output_length + separator + value_length + 1 >= size)
			{
				break;
			}

			if (separator != 0)
			{
				output[output_length++] = ',';
			}
			memcpy(output + output_length, value, value_length);
			output_length += value_length;
			output[output_length] = '\0';
		}

		return true;
	}

	bool serialize_weapon_kills(const saved_rank& saved, char* output, size_t size)
	{
		if (size == 0)
		{
			return false;
		}

		output[0] = '\0';
		size_t output_length = 0;

		for (size_t index = 0; index < saved.weapon_kill_entry_count; ++index)
		{
			if (saved.weapon_kill_item[index] < 0 || saved.weapon_kill_count[index] < 0)
			{
				continue;
			}

			char value[64] = {};
			const int written = _snprintf_s(value, sizeof(value), _TRUNCATE, "%lld:%lld", saved.weapon_kill_item[index], saved.weapon_kill_count[index]);
			if (written <= 0)
			{
				continue;
			}

			const size_t value_length = strlen(value);
			const size_t separator = output_length == 0 ? 0 : 1;
			if (output_length + separator + value_length + 1 >= size)
			{
				break;
			}

			if (separator != 0)
			{
				output[output_length++] = ',';
			}
			memcpy(output + output_length, value, value_length);
			output_length += value_length;
			output[output_length] = '\0';
		}

		return true;
	}

	bool serialize_challenges(const saved_rank& saved, char* output, size_t size)
	{
		if (size == 0)
		{
			return false;
		}

		output[0] = '\0';
		size_t output_length = 0;

		for (size_t index = 0; index < saved.challenge_count_entries; ++index)
		{
			if (saved.challenge_id[index] < 0 || saved.challenge_count[index] < 0)
			{
				continue;
			}

			char value[64] = {};
			const int written = _snprintf_s(value, sizeof(value), _TRUNCATE, "%lld:%lld", saved.challenge_id[index], saved.challenge_count[index]);
			if (written <= 0)
			{
				continue;
			}

			const size_t value_length = strlen(value);
			const size_t separator = output_length == 0 ? 0 : 1;
			if (output_length + separator + value_length + 1 >= size)
			{
				break;
			}

			if (separator != 0)
			{
				output[output_length++] = ',';
			}
			memcpy(output + output_length, value, value_length);
			output_length += value_length;
			output[output_length] = '\0';
		}

		return true;
	}

	bool serialize_collectibles(const saved_rank& saved, char* output, size_t size)
	{
		if (size == 0)
		{
			return false;
		}

		output[0] = '\0';
		size_t output_length = 0;

		for (size_t index = 0; index < saved.collectible_count_entries; ++index)
		{
			char value[80] = {};
			const int written = _snprintf_s(value, sizeof(value), _TRUNCATE, "%s.%lld", saved.collectible_map[index], saved.collectible_index[index]);
			if (written <= 0)
			{
				continue;
			}

			const size_t value_length = strlen(value);
			const size_t separator = output_length == 0 ? 0 : 1;
			if (output_length + separator + value_length + 1 >= size)
			{
				break;
			}

			if (separator != 0)
			{
				output[output_length++] = ',';
			}
			memcpy(output + output_length, value, value_length);
			output_length += value_length;
			output[output_length] = '\0';
		}

		return true;
	}

	bool serialize_maps(const saved_rank& saved, char* output, size_t size)
	{
		if (size == 0)
		{
			return false;
		}

		output[0] = '\0';
		size_t output_length = 0;

		for (size_t index = 0; index < saved.completed_map_count; ++index)
		{
			char value[MAX_MAP_NAME + 32] = {};
			const int written = _snprintf_s(value, sizeof(value), _TRUNCATE, "%s%s:%lld",
				output_length == 0 ? "" : ",", saved.completed_map[index], saved.completed_difficulty[index]);
			if (written <= 0)
			{
				continue;
			}

			const size_t value_length = static_cast<size_t>(written);
			if (output_length + value_length + 1 > size)
			{
				break;
			}
			memcpy(output + output_length, value, value_length + 1);
			output_length += value_length;
		}

		return true;
	}

	bool serialize_purchased(const saved_rank& saved, char* output, size_t size)
	{
		if (size == 0)
		{
			return false;
		}

		output[0] = '\0';
		size_t output_length = 0;

		for (size_t index = 0; index < saved.purchased_count; ++index)
		{
			char value[32] = {};
			const int written = _snprintf_s(value, sizeof(value), _TRUNCATE, "%lld", saved.purchased[index]);
			if (written <= 0)
			{
				continue;
			}

			const size_t value_length = strlen(value);
			const size_t separator = output_length == 0 ? 0 : 1;
			if (output_length + separator + value_length + 1 >= size)
			{
				break;
			}

			if (separator != 0)
			{
				output[output_length++] = ',';
			}
			memcpy(output + output_length, value, value_length);
			output_length += value_length;
			output[output_length] = '\0';
		}

		return true;
	}

	bool serialize(const saved_rank& saved, char* output, size_t size)
	{
		thread_local char purchased_data[2048];
		thread_local char weaponxp_data[8192];
		thread_local char weaponkills_data[8192];
		thread_local char challenges_data[4096];
		thread_local char collectibles_data[8192];
		thread_local char maps_data[8192];
		serialize_purchased(saved, purchased_data, sizeof(purchased_data));
		serialize_weapon_xp(saved, weaponxp_data, sizeof(weaponxp_data));
		serialize_weapon_kills(saved, weaponkills_data, sizeof(weaponkills_data));
		serialize_challenges(saved, challenges_data, sizeof(challenges_data));
		serialize_collectibles(saved, collectibles_data, sizeof(collectibles_data));
		serialize_maps(saved, maps_data, sizeof(maps_data));

				const int length = _snprintf_s(output, size, _TRUNCATE,
			"xp=%lld\r\nkits=%lld\r\nweaponxp=%s\r\nweaponkills=%s\r\nchallenges=%s\r\npurchased=%s\r\ncollectibles=%s\r\nmaps=%s\r\n",
			saved.xp, saved.kits, weaponxp_data, weaponkills_data, challenges_data, purchased_data, collectibles_data, maps_data);
		return length > 0;
	}

	void publish_dvars(const saved_rank& saved)
	{
		char value[32] = {};

		_snprintf_s(value, sizeof(value), _TRUNCATE, "%lld", saved.xp);
		game::Dvar_SetFromStringByName(XP_DVAR, value, true);

		_snprintf_s(value, sizeof(value), _TRUNCATE, "%lld", saved.kits);
		game::Dvar_SetFromStringByName(KITS_DVAR, value, true);

		char weaponxp[8192] = {};
		serialize_weapon_xp(saved, weaponxp, sizeof(weaponxp));
		game::Dvar_SetFromStringByName(WEAPON_XP_DVAR, weaponxp, true);

		char weaponkills[8192] = {};
		serialize_weapon_kills(saved, weaponkills, sizeof(weaponkills));
		game::Dvar_SetFromStringByName(WEAPON_KILLS_DVAR, weaponkills, true);

		char challenges[4096] = {};
		serialize_challenges(saved, challenges, sizeof(challenges));
		game::Dvar_SetFromStringByName(CHALLENGES_DVAR, challenges, true);

		char purchased[2048] = {};
		serialize_purchased(saved, purchased, sizeof(purchased));
		game::Dvar_SetFromStringByName(PURCHASED_ITEMS_DVAR, purchased, true);

		char collectibles[8192] = {};
		serialize_collectibles(saved, collectibles, sizeof(collectibles));
		game::Dvar_SetFromStringByName(COLLECTIBLES_DVAR, collectibles, true);

		game::Dvar_SetFromStringByName(LOADED_DVAR, saved.valid ? "1" : "0", true);
	}

	void ensure_save_file()
	{
		std::lock_guard<std::mutex> lock(save_mutex);

		char path[MAX_PATH] = {};
		save_path(path, sizeof(path));

		HANDLE file = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
			OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
		if (file != INVALID_HANDLE_VALUE)
		{
			CloseHandle(file);
			return;
		}

		saved_rank saved;
		char data[256] = {};
		if (serialize(saved, data, sizeof(data)))
		{
			write_path(path, data, strlen(data));
		}
	}

	bool write_save_file(const char* data, size_t size)
	{
		std::lock_guard<std::mutex> lock(save_mutex);

		char path[MAX_PATH] = {};
		save_path(path, sizeof(path));
		return write_path(path, data, size);
	}

	bool write_saved_rank(const saved_rank& saved)
	{
		std::string data(SAVE_BUFFER_SIZE, '\0');
		if (!serialize(saved, data.data(), data.size()))
		{
			return false;
		}
		return write_save_file(data.data(), strlen(data.data()));
	}
}

namespace campaign_rank
{
	void apply()
	{
		game::Dvar_SetFromStringByName("scr_game_rankenabled", "1", true);
		game::Dvar_SetFromStringByName("scr_xpscalecp", "1", true);
		publish_dvars(read_saved_rank());
	}

	int enable(lua::lua_State*)
	{
		ensure_save_file();
		apply();
		return 1;
	}

	int load_xp(lua::lua_State* s)
	{
		ensure_save_file();
		const auto saved = read_saved_rank();
		publish_dvars(saved);
		lua::lua_pushnumber(s, static_cast<lua::HksNumber>(saved.valid ? saved.xp : -1));
		return 1;
	}

	int save_xp(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1 || !lua::lua_isnumber(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.SaveXP requires a numeric xp value");
		}

		auto saved = read_saved_rank();
		saved.xp = static_cast<long long>(lua::lua_tonumber(s, 1));
		if (saved.xp < 0) saved.xp = 0;
		saved.valid = true;

		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	int save_kits(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1 || !lua::lua_isnumber(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.SaveKits requires a numeric kit count");
		}

		auto saved = read_saved_rank();
		saved.kits = static_cast<long long>(lua::lua_tonumber(s, 1));
		if (saved.kits < 0) saved.kits = 0;
		saved.valid = true;

		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	int load_kits(lua::lua_State* s)
	{
		const auto saved = read_saved_rank();
		lua::lua_pushnumber(s, static_cast<lua::HksNumber>(saved.valid ? saved.kits : -1));
		return 1;
	}

	int load_weapon_xp(lua::lua_State* s)
	{
		ensure_save_file();
		const auto saved = read_saved_rank();
		publish_dvars(saved);

		const int argc = hks::hksi_lua_gettop(s);
		if (argc >= 1 && lua::lua_isnumber(s, 1))
		{
			const auto item = static_cast<long long>(lua::lua_tonumber(s, 1));
			lua::lua_pushnumber(s, static_cast<lua::HksNumber>(get_weapon_xp(saved, item)));
			return 1;
		}

		char weaponxp[8192] = {};
		serialize_weapon_xp(saved, weaponxp, sizeof(weaponxp));
		if (weaponxp[0] == '\0')
		{
			// Legacy fallback for old single-value saves.
			_snprintf_s(weaponxp, sizeof(weaponxp), _TRUNCATE, "%lld", saved.weaponxp);
		}
		lua::lua_pushlstring(s, weaponxp, strlen(weaponxp));
		return 1;
	}

	int save_weapon_xp(lua::lua_State* s)
	{
		const int argc = hks::hksi_lua_gettop(s);
		if (argc < 1 || !lua::lua_isnumber(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.SaveWeaponXP requires weapon xp (and optional item index)");
		}

		auto saved = read_saved_rank();
		const auto xp = static_cast<long long>(lua::lua_tonumber(s, 1));

		if (argc >= 2 && lua::lua_isnumber(s, 2))
		{
			const auto item = static_cast<long long>(lua::lua_tonumber(s, 2));
			if (item < 0 || xp < 0)
			{
				lua::lua_pushboolean(s, 0);
				return 1;
			}
			set_weapon_xp(saved, item, xp);
		}
		else
		{
			// Legacy single-value write: keep it as fallback entry -1.
			const long long value = xp < 0 ? 0 : xp;
			saved.weaponxp = value;
			set_weapon_xp(saved, -1, value);
		}

		saved.valid = true;
		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}


	int load_weapon_kills(lua::lua_State* s)
	{
		ensure_save_file();
		const auto saved = read_saved_rank();
		publish_dvars(saved);

		const int argc = hks::hksi_lua_gettop(s);
		if (argc >= 1 && lua::lua_isnumber(s, 1))
		{
			const auto item = static_cast<long long>(lua::lua_tonumber(s, 1));
			lua::lua_pushnumber(s, static_cast<lua::HksNumber>(get_weapon_kills(saved, item)));
			return 1;
		}

		char weaponkills[8192] = {};
		serialize_weapon_kills(saved, weaponkills, sizeof(weaponkills));
		lua::lua_pushlstring(s, weaponkills, strlen(weaponkills));
		return 1;
	}

	int save_weapon_kills(lua::lua_State* s)
	{
		const int argc = hks::hksi_lua_gettop(s);
		if (argc < 2 || !lua::lua_isnumber(s, 1) || !lua::lua_isnumber(s, 2))
		{
			return lua::luaL_error(s, "CampaignRank.SaveWeaponKills requires kills and item index");
		}

		auto saved = read_saved_rank();
		const auto kills = static_cast<long long>(lua::lua_tonumber(s, 1));
		const auto item = static_cast<long long>(lua::lua_tonumber(s, 2));
		if (item < 0 || kills < 0)
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}
		set_weapon_kills(saved, item, kills);
		saved.valid = true;
		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	int load_challenge(lua::lua_State* s)
	{
		ensure_save_file();
		const auto saved = read_saved_rank();
		publish_dvars(saved);

		const int argc = hks::hksi_lua_gettop(s);
		if (argc >= 1 && lua::lua_isnumber(s, 1))
		{
			const auto id = static_cast<long long>(lua::lua_tonumber(s, 1));
			lua::lua_pushnumber(s, static_cast<lua::HksNumber>(get_challenge_count(saved, id)));
			return 1;
		}

		char challenges[4096] = {};
		serialize_challenges(saved, challenges, sizeof(challenges));
		lua::lua_pushlstring(s, challenges, strlen(challenges));
		return 1;
	}

	int save_challenge(lua::lua_State* s)
	{
		const int argc = hks::hksi_lua_gettop(s);
		if (argc < 2 || !lua::lua_isnumber(s, 1) || !lua::lua_isnumber(s, 2))
		{
			return lua::luaL_error(s, "CampaignRank.SaveChallenge requires challenge id and count");
		}

		auto saved = read_saved_rank();
		const auto id = static_cast<long long>(lua::lua_tonumber(s, 1));
		auto count = static_cast<long long>(lua::lua_tonumber(s, 2));
		if (id < 0 || count < 0)
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}
		if (count > 0x7fffffffLL) count = 0x7fffffffLL;
		set_challenge_count(saved, id, count);
		saved.valid = true;
		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	int increment_challenge(lua::lua_State* s)
	{
		const int argc = hks::hksi_lua_gettop(s);
		if (argc < 1 || !lua::lua_isnumber(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.IncrementChallenge requires a challenge id");
		}

		auto saved = read_saved_rank();
		const auto id = static_cast<long long>(lua::lua_tonumber(s, 1));
		if (id < 0)
		{
			lua::lua_pushnumber(s, static_cast<lua::HksNumber>(0));
			return 1;
		}

		long long amount = 1;
		if (argc >= 2 && lua::lua_isnumber(s, 2))
		{
			amount = static_cast<long long>(lua::lua_tonumber(s, 2));
			if (amount < 0) amount = 0;
		}

		long long count = get_challenge_count(saved, id) + amount;
		if (count < 0) count = 0;
		if (count > 0x7fffffffLL) count = 0x7fffffffLL;
		set_challenge_count(saved, id, count);
		saved.valid = true;
		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushnumber(s, static_cast<lua::HksNumber>(written ? count : get_challenge_count(saved, id)));
		return 1;
	}
	int load_collectibles(lua::lua_State* s)
	{
		ensure_save_file();
		const auto saved = read_saved_rank();
		publish_dvars(saved);

		const int argc = hks::hksi_lua_gettop(s);
		if (argc >= 2 && hks::hksi_lua_isstring(s, 1) && lua::lua_isnumber(s, 2))
		{
			const char* map_name = lua::lua_tostring(s, 1);
			const auto index = static_cast<long long>(lua::lua_tonumber(s, 2));
			lua::lua_pushboolean(s, has_collectible(saved, map_name, index) ? 1 : 0);
			return 1;
		}

		char collectibles[8192] = {};
		serialize_collectibles(saved, collectibles, sizeof(collectibles));
		lua::lua_pushlstring(s, collectibles, strlen(collectibles));
		return 1;
	}

	int save_collectible(lua::lua_State* s)
	{
		const int argc = hks::hksi_lua_gettop(s);
		if (argc < 2 || !hks::hksi_lua_isstring(s, 1) || !lua::lua_isnumber(s, 2))
		{
			return lua::luaL_error(s, "CampaignRank.SaveCollectible requires map name and index");
		}

		const char* map_name = lua::lua_tostring(s, 1);
		if (map_name == nullptr || map_name[0] == '\0')
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}

		auto saved = read_saved_rank();
		const auto index = static_cast<long long>(lua::lua_tonumber(s, 2));
		set_collectible(saved, map_name, index);
		saved.valid = true;
		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	// Returns "map:difficulty,...". Only reads the file (no dvar publishing), so the
	// UI can call it from stat lookups that run during map load.
	int load_maps(lua::lua_State* s)
	{
		const auto saved = read_saved_rank();
		char maps[8192] = {};
		serialize_maps(saved, maps, sizeof(maps));
		lua::lua_pushlstring(s, maps, strlen(maps));
		return 1;
	}

	int save_map(lua::lua_State* s)
	{
		const int argc = hks::hksi_lua_gettop(s);
		if (argc < 1 || !hks::hksi_lua_isstring(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.SaveMap requires a map name (and optional difficulty)");
		}

		const char* map_name = lua::lua_tostring(s, 1);
		const long long difficulty = argc >= 2 && lua::lua_isnumber(s, 2)
			? static_cast<long long>(lua::lua_tonumber(s, 2))
			: 0;

		auto saved = read_saved_rank();
		const bool written = set_completed_map(saved, map_name, difficulty) && write_saved_rank(saved);
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	int is_purchased_item(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1 || !lua::lua_isnumber(s, 1))
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}

		const auto item = static_cast<long long>(lua::lua_tonumber(s, 1));
		if (item < 0)
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}

		const auto saved = read_saved_rank();
		lua::lua_pushboolean(s, has_purchased_item(saved, item) ? 1 : 0);
		return 1;
	}

	int save_purchased_item(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1 || !lua::lua_isnumber(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.SavePurchasedItem requires a numeric item index");
		}

		const auto item = static_cast<long long>(lua::lua_tonumber(s, 1));
		if (item < 0)
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}

		auto saved = read_saved_rank();
		if (!add_purchased_item(saved, item))
		{
			lua::lua_pushboolean(s, 0);
			return 1;
		}

		saved.valid = true;
		const bool written = write_saved_rank(saved);
		if (written)
		{
			publish_dvars(saved);
		}
		lua::lua_pushboolean(s, written ? 1 : 0);
		return 1;
	}

	int set_kit_restore(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1 || !lua::lua_isnumber(s, 1))
		{
			return lua::luaL_error(s, "CampaignRank.SetKitRestore requires a numeric kit count");
		}

		auto amount = static_cast<long long>(lua::lua_tonumber(s, 1));
		if (amount < 0) amount = 0;
		if (amount > 10000) amount = 10000;

		char value[32] = {};
		_snprintf_s(value, sizeof(value), _TRUNCATE, "%lld", amount);
		game::Dvar_SetFromStringByName(KIT_RESTORE_DVAR, value, true);
		lua::lua_pushboolean(s, 1);
		return 1;
	}

	int set_save_path(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1)
		{
			return lua::luaL_error(s, "CampaignRank.SetSavePath requires a string path");
		}
		const char* path = lua::lua_tostring(s, 1);
		if (path == nullptr || path[0] == '\0')
		{
			return lua::luaL_error(s, "CampaignRank.SetSavePath requires a non-empty string path");
		}
		_snprintf_s(configured_save_path, sizeof(configured_save_path), _TRUNCATE, "%s", path);
		ensure_save_file();
		lua::lua_pushboolean(s, 1);
		return 1;
	}

	int get_save_path(lua::lua_State* s)
	{
		char path[MAX_PATH] = {};
		save_path(path, sizeof(path));
		lua::lua_pushlstring(s, path, strlen(path));
		return 1;
	}

	int debug_log(lua::lua_State* s)
	{
		if (hks::hksi_lua_gettop(s) < 1 || !hks::hksi_lua_isstring(s, 1))
		{
			return 0;
		}
		const char* message = lua::lua_tostring(s, 1);
		if (message == nullptr)
		{
			return 0;
		}

		char path[MAX_PATH] = {};
		char directory[MAX_PATH] = {};
		save_path(path, sizeof(path));
		parent_path(directory, sizeof(directory), path);
		_snprintf_s(path, sizeof(path), _TRUNCATE, "%s\\leveling_debug.txt", directory);

		char directory_path[MAX_PATH] = {};
		parent_path(directory_path, sizeof(directory_path), path);
		create_directories(directory_path);

		HANDLE file = CreateFileA(path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
			OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
		bool ok = false;
		if (file != INVALID_HANDLE_VALUE)
		{
			const size_t message_length = strlen(message);
			DWORD written = 0;
			ok = WriteFile(file, message, static_cast<DWORD>(message_length), &written, nullptr) &&
				written == static_cast<DWORD>(message_length);
			if (ok)
			{
				written = 0;
				ok = WriteFile(file, "\r\n", 2, &written, nullptr) && written == 2;
			}
			CloseHandle(file);
		}

		lua::lua_pushboolean(s, ok ? 1 : 0);
		return 1;
	}

	class component final : public component_interface
	{
	public:
		void lua_start() override
		{
			apply();

			const lua::luaL_Reg CampaignRankLibrary[] =
			{
				{"Enable", enable},
				{"LoadXP", load_xp},
				{"SaveXP", save_xp},
				{"SaveKits", save_kits},
				{"LoadKits", load_kits},
				{"LoadWeaponXP", load_weapon_xp},
				{"SaveWeaponXP", save_weapon_xp},
				{"LoadWeaponKills", load_weapon_kills},
				{"SaveWeaponKills", save_weapon_kills},
				{"LoadChallenge", load_challenge},
				{"SaveChallenge", save_challenge},
				{"IncrementChallenge", increment_challenge},
				{"LoadCollectibles", load_collectibles},
				{"SaveCollectible", save_collectible},
				{"LoadMaps", load_maps},
				{"SaveMap", save_map},
				{"IsPurchasedItem", is_purchased_item},
				{"SavePurchasedItem", save_purchased_item},
				{"SetKitRestore", set_kit_restore},
				{"SetSavePath", set_save_path},
				{"GetSavePath", get_save_path},
				{"Debug", debug_log},
				{nullptr, nullptr},
			};
			hks::hksI_openlib(game::UI_luaVM(), "CampaignRank", CampaignRankLibrary, 0, 1);
		}

		void start_hooks() override
		{
			apply();
		}
	};
}

REGISTER_COMPONENT(campaign_rank::component)
