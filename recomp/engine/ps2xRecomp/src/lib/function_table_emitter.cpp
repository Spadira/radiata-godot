#include "ps2recomp/Emitters/function_table_emitter.h"
#include "ps2recomp/code_generator.h"
#include "ps2recomp/ps2_recompiler.h"
#include "ps2recomp/recompiler_reporter.h"
#include "ps2recomp/types.h"

#include <algorithm>
#include <cstdint>
#include <sstream>
#include <stdexcept>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ps2recomp
{
    FunctionTableEmitter::FunctionTableEmitter(CodeGenerator &codeGenerator)
        : m_codeGenerator(codeGenerator)
    {
    }

    std::string FunctionTableEmitter::emit(const std::vector<Function> &functions, const std::map<uint32_t, std::string> &stubs)
    {
        (void)stubs;

        CodeGenerator &cg = m_codeGenerator;
        std::vector<std::pair<uint32_t, std::string>> entries;
        std::unordered_set<uint32_t> registeredAddresses;

        auto addEntry = [&](uint32_t address, const std::string &name)
        {
            if (name.empty())
            {
                return;
            }
            if ((address & 3u) != 0u)
            {
                std::ostringstream oss;
                oss << "Unaligned function table entry for " << name << " at 0x" << std::hex << address;

                if (cg.m_reporter)
                {
                    cg.m_reporter->errorAt("function-table", name, address, oss.str());
                }

                throw std::runtime_error(oss.str());
            }
            if (!registeredAddresses.insert(address).second)
            {
                return;
            }
            entries.emplace_back(address, name);
        };

        std::vector<std::pair<uint32_t, std::string>> normalFunctions;
        std::vector<std::pair<uint32_t, std::string>> stubFunctions;
        std::vector<std::pair<uint32_t, std::string>> systemCallFunctions;
        std::vector<std::pair<uint32_t, std::string>> libraryFunctions;

        for (const auto &function : functions)
        {
            if (!function.isRecompiled && !function.isStub && !function.isSkipped)
                continue;

            std::string generatedName = cg.getFunctionName(function.start);

            if (function.isSkipped)
            {
                libraryFunctions.emplace_back(function.start, generatedName);
            }
            else if (function.isStub)
            {
                const auto target = PS2Recompiler::resolveStubTarget(function.name);
                if (target == StubTarget::Syscall)
                {
                    systemCallFunctions.emplace_back(function.start, generatedName);
                }
                else
                {
                    stubFunctions.emplace_back(function.start, generatedName);
                }
            }
            else
            {
                normalFunctions.emplace_back(function.start, generatedName);
            }
        }

        if (cg.m_bootstrapInfo.valid)
        {
            std::string entryTarget = cg.m_bootstrapInfo.entryName;
            if (entryTarget.empty())
            {
                entryTarget = cg.getFunctionName(cg.m_bootstrapInfo.entry);
            }
            if (entryTarget.empty())
            {
                throw std::runtime_error("No entry function name available for registration.");
            }
            addEntry(cg.m_bootstrapInfo.entry, entryTarget);
        }

        for (const auto &[address, name] : normalFunctions)
        {
            addEntry(address, name);
        }

        for (const auto &[ownerStart, targets] : cg.m_resumeEntryTargetsByOwner)
        {
            const std::string ownerName = cg.getFunctionName(ownerStart);
            if (ownerName.empty())
            {
                continue;
            }

            for (uint32_t target : targets)
            {
                addEntry(target, ownerName);
            }
        }

        for (const auto &[address, name] : stubFunctions)
        {
            addEntry(address, name);
        }
        for (const auto &[address, name] : systemCallFunctions)
        {
            addEntry(address, name);
        }
        for (const auto &[address, name] : libraryFunctions)
        {
            addEntry(address, name);
        }

        std::sort(entries.begin(), entries.end(), [](const auto &a, const auto &b)
                  { return a.first < b.first; });

        uint32_t tableBase = 0u;
        uint32_t tableEnd = 0u;
        uint32_t slotCount = 0u;
        if (!entries.empty())
        {
            tableBase = entries.front().first & ~3u;
            tableEnd = (entries.back().first + 4u + 3u) & ~3u;
            slotCount = (tableEnd - tableBase) >> 2;
        }

        std::stringstream ss;
        ss << "#include \"ps2_runtime.h\"\n";
        ss << "#include \"ps2_recompiled_functions.h\"\n";
        ss << "#include \"ps2_stubs.h\"\n";
        ss << "#include \"ps2_recompiled_stubs.h\"//this will give duplicated erros because runtime maybe has it define already, just delete the TODOS ones\n";
        ss << "#include \"ps2_syscalls.h\"\n\n";

        // PLAN 12.732 -- VARIANT BUILD: EMIT A RE-REGISTRATION FUNCTION, NOT THE TABLE.
        // The table itself, its base/end/slot-count and the startup initializer belong to the
        // BASE build alone; emitting them again from a variant build would define the same
        // globals two or three times. A variant build instead emits ONE function that
        // repopulates the bank's slots on demand.
        //
        // ⚠ IT CLEARS THE RANGE FIRST, AND THAT IS NOT OPTIONAL. The dispatch table is SPARSE
        // (measured: 247,551 of 814,078 slots populated), and the populated slot SET differs
        // between variants -- different function boundaries, different interior resume entries.
        // Overwriting without clearing would leave OUTGOING-variant pointers at addresses the
        // incoming variant does not define, and lookupFunction returns those happily with no
        // diagnostic: a call would land in a completely unrelated function of the wrong image.
        // That is the same class of silent corruption as the 12.730 wedge, so clear then fill.
        //
        // Slots are indexed off the BASE build's g_ps2RecompiledFunctionTableBase, never off a
        // base recomputed from this variant's own entries (which cover only the bank and would
        // therefore be a different, wrong origin).
        if (!cg.bankVariantSuffix().empty())
        {
            const std::string fn = "ps2RegisterBankVariant" + cg.bankVariantSuffix();
            ss << "// PLAN 12.732 -- swap-bank variant registration (generated).\n";
            ss << "extern const uint32_t g_ps2RecompiledFunctionTableBase;\n";
            ss << "extern const uint32_t g_ps2RecompiledFunctionTableSlotCount;\n";
            ss << "extern PS2Runtime::RecompiledFunction g_ps2RecompiledFunctionTable[];\n\n";
            ss << "void " << fn << "()\n{\n";
            ss << "    const uint32_t base = g_ps2RecompiledFunctionTableBase;\n";
            ss << "    const uint32_t slots = g_ps2RecompiledFunctionTableSlotCount;\n";
            for (const auto &r : cg.bankRangesForEmit())
            {
                ss << "    for (uint32_t a = 0x" << std::hex << r.first << "u; a < 0x" << r.second
                   << "u; a += 4u) {\n" << std::dec;
                ss << "        if (a < base) continue;\n";
                ss << "        const uint32_t s = (a - base) >> 2;\n";
                ss << "        if (s < slots) g_ps2RecompiledFunctionTable[s] = nullptr;\n";
                ss << "    }\n";
            }
            uint32_t emitted = 0u;
            for (const auto &[address, name] : entries)
            {
                if (!cg.isBankAddress(address))
                {
                    continue;
                }
                ss << "    { const uint32_t s = (0x" << std::hex << address
                   << "u - base) >> 2; if (s < slots) g_ps2RecompiledFunctionTable[s] = " << name
                   << "; }\n" << std::dec;
                ++emitted;
            }
            ss << "}\n";
            if (cg.m_reporter)
            {
                cg.m_reporter->info("function-table",
                                    fn + ": " + std::to_string(emitted) + " bank slots");
            }
            return ss.str();
        }

        ss << "extern const uint32_t g_ps2RecompiledFunctionTableBase = 0x" << std::hex << tableBase << "u;\n";
        ss << "extern const uint32_t g_ps2RecompiledFunctionTableEnd = 0x" << std::hex << tableEnd << "u;\n";
        ss << "extern const uint32_t g_ps2RecompiledFunctionTableSlotCount = " << std::dec << slotCount << "u;\n";
        ss << "PS2Runtime::RecompiledFunction g_ps2RecompiledFunctionTable[" << std::dec << (slotCount == 0u ? 1u : slotCount) << "u] = {};\n\n";

        ss << "namespace {\n";
        ss << "struct GeneratedFunctionTableInitializer {\n";
        ss << "    GeneratedFunctionTableInitializer() {\n";
        for (const auto &[address, name] : entries)
        {
            const uint32_t slot = (address - tableBase) >> 2;
            ss << "        g_ps2RecompiledFunctionTable[" << std::dec << slot << "] = " << name
               << "; // 0x" << std::hex << address << std::dec << "\n";
        }
        ss << "    }\n";
        ss << "};\n";
        ss << "static const GeneratedFunctionTableInitializer g_generatedFunctionTableInitializer;\n";
        ss << "}\n";

        return ss.str();
    }
}
