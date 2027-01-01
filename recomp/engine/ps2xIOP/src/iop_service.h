#pragma once

#include "ps2x/iop/iop_host.h"
#include "ps2x/iop/iop_types.h"

#include <functional>
#include <memory>
#include <span>
#include <string>
#include <vector>

namespace ps2x::iop::detail
{
    class IopService
    {
    public:
        virtual ~IopService() = default;

        [[nodiscard]] virtual std::string_view name() const = 0;
        [[nodiscard]] virtual std::span<const uint32_t> sids() const = 0;
        virtual void reset() = 0;

        [[nodiscard]] virtual RpcAbi selectRpcAbi(const RpcAbiRequest &request) const
        {
            (void)request;
            return RpcAbi::RuntimeDefault;
        }

        [[nodiscard]] virtual RpcResult handleRpc(const RpcRequest &request) = 0;

        virtual void onSifTransfer(const SifTransfer &transfer)
        {
            (void)transfer;
        }

        // One video frame has passed.
        virtual void frame() {}
        // True if the service has its own I/O processor memory, so transfers must not be copied into the game's.
        [[nodiscard]] virtual bool ownsIopMemory() { return false; }

        // Save states: calls io(address, size) for everything that must survive.
        virtual void state(const std::function<void(void *, size_t)> &io)
        {
            (void)io;
        }

        virtual void appendDebugMetrics(std::vector<DebugMetric> &metrics) const
        {
            (void)metrics;
        }
    };

    using ServiceList = std::vector<std::unique_ptr<IopService>>;
    using ProfileFactory = std::function<ServiceList(IopHost &, const GameIdentity &)>;

    struct ProfileDefinition
    {
        std::string id;
        std::string provider = "builtin";
        GameMatcher matcher;
        ProfileFactory factory;
    };

    ServiceList createCoreServices(IopHost &host);
    std::vector<ProfileDefinition> createBuiltinProfiles();
}
