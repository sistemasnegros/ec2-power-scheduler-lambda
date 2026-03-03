const {
  EC2Client,
  StartInstancesCommand,
  StopInstancesCommand,
} = require("@aws-sdk/client-ec2");

class RequestValidator {
  static parseEvent(event) {
    if (!event) return {};
    if (typeof event.body === "string") return JSON.parse(event.body);
    return event;
  }

  static validate(payload) {
    const action = String(payload?.action || "").toLowerCase();
    const instanceIds = payload?.instanceIds;

    if (!["start", "stop"].includes(action)) {
      throw new ValidationError("'action' must be 'start' or 'stop'.");
    }

    if (!Array.isArray(instanceIds) || instanceIds.length === 0) {
      throw new ValidationError("'instanceIds' must be a non-empty array.");
    }

    const invalidIds = instanceIds.filter(
      (id) => typeof id !== "string" || !/^i-[a-f0-9]{8,32}$/i.test(id)
    );
    if (invalidIds.length > 0) {
      throw new ValidationError("Invalid EC2 instance IDs found.", {
        invalidIds,
      });
    }

    return { action, instanceIds };
  }
}

class EC2PowerService {
  constructor(client) {
    this.client = client;
  }

  async execute(action, instanceIds) {
    if (action === "start") return this.start(instanceIds);
    return this.stop(instanceIds);
  }

  async start(instanceIds) {
    const result = await this.client.send(
      new StartInstancesCommand({ InstanceIds: instanceIds })
    );
    return {
      message: "Start request sent.",
      instances: result.StartingInstances || [],
    };
  }

  async stop(instanceIds) {
    const result = await this.client.send(
      new StopInstancesCommand({ InstanceIds: instanceIds })
    );
    return {
      message: "Stop request sent.",
      instances: result.StoppingInstances || [],
    };
  }
}

class ValidationError extends Error {
  constructor(message, details = {}) {
    super(message);
    this.name = "ValidationError";
    this.details = details;
  }
}

const ec2Client = new EC2Client({ region: process.env.AWS_REGION });
const powerService = new EC2PowerService(ec2Client);

exports.handler = async (event) => {
  try {
    const payload = RequestValidator.parseEvent(event);
    const { action, instanceIds } = RequestValidator.validate(payload);

    console.log("Processing EC2 power action", {
      action,
      instanceCount: instanceIds.length,
    });

    const result = await powerService.execute(action, instanceIds);
    return jsonResponse(200, result);
  } catch (error) {
    if (error instanceof ValidationError) {
      return jsonResponse(400, {
        message: error.message,
        ...error.details,
      });
    }

    console.error("Unhandled error", {
      message: error.message,
      stack: error.stack,
      name: error.name,
    });

    return jsonResponse(500, {
      message: "Internal server error.",
    });
  }
};

function jsonResponse(statusCode, body) {
  return {
    statusCode,
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  };
}
